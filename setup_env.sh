#!/usr/bin/env bash
# ==============================================================================
#  SURVEILLANCE ROBOT - COMPLETE ENVIRONMENT SETUP
# ------------------------------------------------------------------------------
#  Target : Ubuntu 24.04 (WSL2 or native)
#  Stack  : ROS 2 Jazzy, Gazebo Harmonic (ros_gz), Nav2, SLAM Toolbox,
#           TurtleBot3 (waffle), rosbridge, YOLOv8 (Ultralytics), tmux
#
#  Usage (run from anywhere, as a normal user - NOT with sudo):
#     bash setup_env.sh                   full install + build (safe to re-run)
#     bash setup_env.sh --check           verify an existing installation
#     bash setup_env.sh --with-backends   also set up backend/ and ai_backend/ venvs
#     WS=/some/path bash setup_env.sh     use a different workspace folder
#
#  Companion script: run_all.sh starts the whole system (this file replaces the
#  old setup_turtlebot3.sh - the TurtleBot3 clones are done in step 8).
#
#  Design rules:
#   * Idempotent  - re-running skips whatever is already done.
#   * Network-safe - downloads are retried; apt/pip use long timeouts.
#   * Never touches Ubuntu's system Python with pip (PEP 668 safe).
#   * Ubuntu's NumPy 1.26 / OpenCV stay in charge of ROS; YOLO lives in its
#     own venv which is linked in via a .pth file (no activation needed).
# ==============================================================================

set -Eeuo pipefail

# ------------------------------------------------------------------------------
# 0. SETTINGS
# ------------------------------------------------------------------------------
WS="${WS:-$HOME/surveillance_ws}"          # workspace root
ROS_DISTRO="jazzy"
YOLO_VENV="$WS/.venv_yolo"                 # isolated Python env for Ultralytics
YOLO_MODEL_URL="https://github.com/ultralytics/assets/releases/download/v8.3.0/yolov8n.pt"
ROS_DOMAIN="30"                            # must match run_all.sh / Flutter app
PY_MINOR="$(python3 -c 'import sys; print(f"{sys.version_info.minor}")' 2>/dev/null || echo 12)"
PTH_FILE="/usr/local/lib/python3.${PY_MINOR}/dist-packages/surveillance_yolo_venv.pth"

MODE="install"
WITH_BACKENDS=0
for arg in "$@"; do
    case "$arg" in
        --check)         MODE="check" ;;
        --with-backends) WITH_BACKENDS=1 ;;
        -h|--help)       sed -n '2,22p' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg"; exit 2 ;;
    esac
done

# Stop ~/.local Python packages from overriding Ubuntu's packages while
# installing and building ROS packages.
export PYTHONNOUSERSITE=1
export DEBIAN_FRONTEND=noninteractive

# ------------------------------------------------------------------------------
# 1. HELPER FUNCTIONS
# ------------------------------------------------------------------------------
info() { printf '\n\033[1;34m[setup]\033[0m %s\n' "$*"; }
warn() { printf '\n\033[1;33m[setup] WARNING:\033[0m %s\n' "$*" >&2; }
fail() { printf '\n\033[1;31m[setup] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }

# Report the failing line for any unexpected error.
trap 'printf "\n\033[1;31m[setup] Failed at line %s: %s\033[0m\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

# Run a command up to N times (flaky mirrors / WSL networking).
retry() {
    local tries="$1"; shift
    local n=1
    until "$@"; do
        if (( n >= tries )); then
            warn "Command failed after $tries attempts: $*"
            return 1
        fi
        warn "Attempt $n/$tries failed, retrying in 5s: $*"
        n=$((n + 1)); sleep 5
    done
}

# ROS setup scripts reference unset variables, so relax 'set -u' around them.
source_ros() {
    set +u
    # shellcheck disable=SC1090
    source "/opt/ros/$ROS_DISTRO/setup.bash"
    set -u
}

# apt wrapper: non-interactive, retries, resumes after an interrupted download.
APT_OPTS=(-y -o Acquire::Retries=5 -o Acquire::http::Timeout=60 -o Dpkg::Options::=--force-confold)
apt_install() { retry 3 sudo -E apt-get install "${APT_OPTS[@]}" "$@"; }

# Install a list of apt packages, skipping any that do not exist (reports them).
apt_install_optional() {
    local p
    for p in "$@"; do
        if apt-cache show "$p" >/dev/null 2>&1; then
            apt_install "$p" || warn "Could not install optional package $p"
        else
            warn "Package not available, skipped: $p"
        fi
    done
}

# ------------------------------------------------------------------------------
# 2. CHECK MODE  (bash setup_env.sh --check)
# ------------------------------------------------------------------------------
if [[ "$MODE" == "check" ]]; then
    info "Checking installation"
    missing=0
    bad() { echo "  [MISSING] $*"; missing=1; }
    ok()  { echo "  [ok]      $*"; }

    [[ -d "/opt/ros/$ROS_DISTRO" ]] && ok "ROS 2 $ROS_DISTRO" || bad "ROS 2 $ROS_DISTRO"
    for c in colcon rosdep tmux git; do has "$c" && ok "command $c" || bad "command $c"; done

    for p in ros-jazzy-navigation2 ros-jazzy-nav2-bringup ros-jazzy-rosbridge-server \
             ros-jazzy-ros-gz ros-jazzy-slam-toolbox ros-jazzy-cv-bridge \
             ros-jazzy-image-transport-plugins ros-jazzy-robot-localization; do
        dpkg -s "$p" >/dev/null 2>&1 && ok "apt $p" || bad "apt $p"
    done

    # System Python must see Ubuntu's NumPy 1.26 and OpenCV.
    python3 - <<'PY' && ok "system NumPy/SciPy/OpenCV" || bad "system NumPy/SciPy/OpenCV"
import numpy, cv2, scipy
assert numpy.__version__.startswith("1.26."), f"NumPy {numpy.__version__}"
print("    NumPy", numpy.__version__, "| OpenCV", cv2.__version__, "| SciPy", scipy.__version__)
PY

    python3 -c "import os, numpy; assert os.path.isfile(os.path.join(numpy.get_include(), 'numpy', 'ndarrayobject.h'))" 2>/dev/null \
        && ok "NumPy C headers" || bad "NumPy C headers (needed to build ROS messages)"

    # ultralytics must be importable by plain system python (how ROS runs it).
    python3 - <<'PY' && ok "ultralytics visible to ROS python" || bad "ultralytics not visible to system python (.pth link)"
import ultralytics, torch
print("    Ultralytics", ultralytics.__version__, "| torch", torch.__version__)
PY

    [[ -f "$WS/yolov8n.pt" ]]            && ok "yolov8n.pt"          || bad "$WS/yolov8n.pt"
    [[ -f "$WS/install/setup.bash" ]]    && ok "workspace built"     || bad "workspace not built"
    for r in DynamixelSDK turtlebot3_msgs turtlebot3 turtlebot3_simulations; do
        [[ -d "$WS/src/$r" ]] && ok "src/$r" || bad "src/$r"
    done

    if [[ -f "$WS/install/setup.bash" ]]; then
        source_ros
        set +u; source "$WS/install/setup.bash"; set -u
        for pkg in surveillance_bringup custom_navigation vision_perception turtlebot3_gazebo; do
            ros2 pkg prefix "$pkg" >/dev/null 2>&1 && ok "ros2 package $pkg" || bad "ros2 package $pkg"
        done
    fi

    echo
    if (( missing == 0 )); then echo "All checks passed."; exit 0
    else echo "Some checks failed - re-run: bash setup_env.sh"; exit 1; fi
fi

# ------------------------------------------------------------------------------
# 3. PRE-FLIGHT CHECKS
# ------------------------------------------------------------------------------
info "Pre-flight checks"

[[ "$EUID" -ne 0 ]] || fail "Do not run as root/sudo. Run: bash setup_env.sh (it asks for sudo itself)."
[[ -f /etc/os-release ]] || fail "Cannot identify the operating system."
# shellcheck disable=SC1091
. /etc/os-release
[[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "24.04" ]] \
    || fail "Ubuntu 24.04 required. Detected: ${PRETTY_NAME:-unknown}"

[[ -d "$WS/src" ]] || fail "Workspace source folder not found: $WS/src"
[[ -f "$WS/src/surveillance_bringup/package.xml" ]] \
    || fail "src/surveillance_bringup missing - is $WS the right folder?"

# Windows-checkout safety: a CRLF in a script breaks it on Linux.
sed -i 's/\r$//' "$WS"/run_all.sh "$WS"/setup_turtlebot3.sh 2>/dev/null || true

info "Ubuntu 24.04 detected | workspace: $WS"

# Ask for the sudo password once and keep the ticket alive until we finish.
sudo -v || fail "sudo access is required."
( while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) 2>/dev/null &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT

# Internet reachability (fail early with a clear message).
retry 3 curl -fsSI --max-time 15 https://github.com >/dev/null \
    || fail "Cannot reach github.com - check your internet / WSL network."

# Free disk space (PyTorch + ROS + Gazebo need roughly 10 GB).
avail_gb="$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')"
(( avail_gb >= 10 )) || warn "Only ${avail_gb} GB free; at least 10 GB is recommended."

# ------------------------------------------------------------------------------
# 4. BASE SYSTEM PACKAGES
# ------------------------------------------------------------------------------
info "Repairing any interrupted package installation"
sudo dpkg --configure -a || true
sudo apt-get -f install "${APT_OPTS[@]}" || true

info "Updating package lists"
retry 3 sudo apt-get update -o Acquire::Retries=5

info "Installing base tools, locale and Python system packages"
apt_install \
    locales curl wget git gnupg lsb-release ca-certificates \
    software-properties-common build-essential cmake pkg-config \
    python3 python3-dev python3-pip python3-venv python3-full \
    python3-setuptools python3-wheel \
    python3-colcon-common-extensions python3-rosdep python3-vcstool \
    python3-argcomplete python3-pytest python3-yaml python3-psutil \
    python3-numpy python3-scipy python3-opencv python3-pil \
    libgl1 libglib2.0-0 mesa-utils \
    tmux rsync unzip

# ROS requires a UTF-8 locale.
sudo locale-gen en_US en_US.UTF-8 >/dev/null
sudo update-locale LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8
export LANG=en_US.UTF-8

# ------------------------------------------------------------------------------
# 5. KEEP UBUNTU'S NUMPY / OPENCV IN CHARGE OF ROS
# ------------------------------------------------------------------------------
# Old pip installs in ~/.local (e.g. NumPy 2.x, opencv-python) shadow the Ubuntu
# versions and break ROS (cv_bridge, SciPy). Remove ONLY copies in the user site.
info "Checking for conflicting pip packages in ~/.local"

USER_SITE="$(env -u PYTHONNOUSERSITE python3 -m site --user-site)"
for pkg in numpy opencv-python opencv-python-headless opencv-contrib-python scipy; do
    mod="${pkg//-/_}"
    if compgen -G "$USER_SITE/${mod}-*" >/dev/null || compgen -G "$USER_SITE/${mod}" >/dev/null; then
        warn "Removing user-site package that shadows Ubuntu's: $pkg"
        env -u PYTHONNOUSERSITE python3 -m pip uninstall -y --user --break-system-packages "$pkg" 2>/dev/null \
            || env -u PYTHONNOUSERSITE python3 -m pip uninstall -y --break-system-packages "$pkg" 2>/dev/null \
            || warn "Could not remove $pkg automatically. Delete it manually from $USER_SITE"
    fi
done

# Reinstall Ubuntu's copies ONLY if they are broken (avoids re-downloading 20 MB).
if ! python3 -c "import numpy, scipy, cv2" 2>/dev/null; then
    warn "System NumPy/SciPy/OpenCV are broken; reinstalling"
    sudo -E apt-get install --reinstall "${APT_OPTS[@]}" python3-numpy python3-scipy python3-opencv
fi

python3 - <<'PY'
import numpy, cv2, scipy
print("System NumPy :", numpy.__version__, numpy.__file__)
print("System OpenCV:", cv2.__version__)
print("System SciPy :", scipy.__version__)
if not numpy.__version__.startswith("1.26."):
    raise SystemExit("ERROR: expected Ubuntu NumPy 1.26.x for ROS Jazzy.")
if "/usr/lib/python3/dist-packages" not in numpy.__file__:
    raise SystemExit("ERROR: NumPy is not loading from Ubuntu system packages.")
print("System Python dependencies are compatible.")
PY

# ROS message packages (rosidl_generator_py) compile C code against NumPy's C
# headers. Ubuntu's python3-numpy may not ship them, and the ~/.local NumPy we just
# removed used to provide them - so make sure they exist for the SYSTEM NumPy.
info "Making sure NumPy C headers are available (needed to build ROS messages)"

numpy_header_ok() {
    python3 -c "import os, sys, numpy; sys.exit(0 if os.path.isfile(os.path.join(numpy.get_include(), 'numpy', 'ndarrayobject.h')) else 1)" 2>/dev/null
}

if ! numpy_header_ok; then
    if apt-cache show python3-numpy-dev >/dev/null 2>&1; then
        apt_install python3-numpy-dev
    fi
fi

if ! numpy_header_ok; then
    warn "python3-numpy-dev did not provide the headers; copying them from the matching NumPy 1.26.4 wheel"
    NP_TMP="$(mktemp -d)"
    env -u PYTHONNOUSERSITE python3 -m pip install --no-deps --break-system-packages \
        --target "$NP_TMP" "numpy==1.26.4"
    NP_INC="$(python3 -c 'import numpy; print(numpy.get_include())')"
    sudo mkdir -p "$NP_INC"
    sudo cp -r "$NP_TMP"/numpy/core/include/numpy "$NP_INC"/
    rm -rf "$NP_TMP"
fi

numpy_header_ok || fail "NumPy C headers are still missing; ROS messages cannot be built."
echo "NumPy headers found in: $(python3 -c 'import numpy; print(numpy.get_include())')"

# ------------------------------------------------------------------------------
# 6. ROS 2 JAZZY
# ------------------------------------------------------------------------------
if [[ ! -d "/opt/ros/$ROS_DISTRO" ]]; then
    info "Adding the ROS 2 apt repository"
    sudo add-apt-repository -y universe
    sudo apt-get update -o Acquire::Retries=5

    ROS_APT_SOURCE_VERSION="$(curl -fsSL --max-time 30 \
        https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest \
        | grep -m1 '"tag_name"' | cut -d '"' -f4 || true)"
    ROS_APT_SOURCE_VERSION="${ROS_APT_SOURCE_VERSION:-1.1.0}"   # fallback if API is rate-limited

    retry 3 curl -fL -o /tmp/ros2-apt-source.deb \
        "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ROS_APT_SOURCE_VERSION}/ros2-apt-source_${ROS_APT_SOURCE_VERSION}.${UBUNTU_CODENAME}_all.deb"
    sudo apt-get install -y /tmp/ros2-apt-source.deb
    sudo apt-get update -o Acquire::Retries=5

    info "Installing ROS 2 Jazzy Desktop (large download - please wait)"
    apt_install ros-jazzy-desktop
else
    info "ROS 2 Jazzy already installed"
fi

# ------------------------------------------------------------------------------
# 7. ROS / GAZEBO / NAV2 / BRIDGE PACKAGES USED BY THE PROJECT
# ------------------------------------------------------------------------------
info "Installing ROS, Gazebo, Nav2, SLAM and bridge packages"
sudo apt-get update -o Acquire::Retries=5 >/dev/null
apt_install \
    ros-dev-tools \
    ros-jazzy-ros-gz \
    ros-jazzy-ros-gz-sim \
    ros-jazzy-ros-gz-bridge \
    ros-jazzy-ros-gz-image \
    ros-jazzy-navigation2 \
    ros-jazzy-nav2-bringup \
    ros-jazzy-nav2-map-server \
    ros-jazzy-nav2-amcl \
    ros-jazzy-slam-toolbox \
    ros-jazzy-rosbridge-server \
    ros-jazzy-image-transport \
    ros-jazzy-image-transport-plugins \
    ros-jazzy-compressed-image-transport \
    ros-jazzy-cv-bridge \
    ros-jazzy-vision-opencv \
    ros-jazzy-tf2-ros \
    ros-jazzy-tf2-tools \
    ros-jazzy-tf-transformations \
    ros-jazzy-xacro \
    ros-jazzy-robot-state-publisher \
    ros-jazzy-joint-state-publisher \
    ros-jazzy-robot-localization \
    ros-jazzy-teleop-twist-keyboard \
    python3-transforms3d

# ------------------------------------------------------------------------------
# 8. TURTLEBOT3 SOURCE REPOSITORIES (same list as setup_turtlebot3.sh)
# ------------------------------------------------------------------------------
info "Checking TurtleBot3 source repositories"
mkdir -p "$WS/src"

for repo in DynamixelSDK turtlebot3_msgs turtlebot3 turtlebot3_simulations; do
    if [[ -d "$WS/src/$repo/.git" ]]; then
        info "$repo already present - skipping"
    elif [[ -d "$WS/src/$repo" && -n "$(ls -A "$WS/src/$repo" 2>/dev/null)" ]]; then
        info "$repo already present (not a Git checkout) - leaving it untouched"
    elif [[ -e "$WS/src/$repo" ]]; then
        warn "$repo exists but is empty/invalid - remove it and re-run to clone it"
    else
        info "Cloning $repo"
        retry 3 git clone --depth 1 -b "$ROS_DISTRO" \
            "https://github.com/ROBOTIS-GIT/${repo}.git" "$WS/src/$repo"
    fi
done

# Keep the venv out of 'git status' without touching the shared .gitignore.
mkdir -p "$WS/.git/info" 2>/dev/null || true
if [[ -d "$WS/.git" ]]; then
    for pat in ".venv_yolo/" "backend/.venv/" "ai_backend/.venv/"; do
        grep -Fqx "$pat" "$WS/.git/info/exclude" 2>/dev/null || echo "$pat" >> "$WS/.git/info/exclude"
    done
fi

# ------------------------------------------------------------------------------
# 9. ROSDEP (resolves every <depend> in every package.xml)
# ------------------------------------------------------------------------------
info "Initializing rosdep"
[[ -f /etc/ros/rosdep/sources.list.d/20-default.list ]] || sudo rosdep init
retry 3 rosdep update --rosdistro "$ROS_DISTRO"

source_ros

info "Installing workspace ROS dependencies via rosdep"
rosdep install --from-paths "$WS/src" --ignore-src -r -y --rosdistro "$ROS_DISTRO" \
    || warn "rosdep reported some unresolved keys (usually harmless; the build step will confirm)"

# ------------------------------------------------------------------------------
# 10. YOLO (ULTRALYTICS) VIRTUAL ENVIRONMENT
# ------------------------------------------------------------------------------
# - --system-site-packages: the venv reuses Ubuntu's NumPy/SciPy (no duplicates).
# - NumPy stays pinned to 1.26.4 so it never breaks cv_bridge / SciPy.
# - CPU build of PyTorch is installed first (about 200 MB instead of 2+ GB of
#   CUDA libraries; WSL2 simulation does not need the GPU build).
info "Creating the YOLO Python environment: $YOLO_VENV"

if [[ -d "$YOLO_VENV" && ! -x "$YOLO_VENV/bin/python" ]]; then
    warn "Broken venv found; recreating"; rm -rf "$YOLO_VENV"
fi
[[ -d "$YOLO_VENV" ]] || python3 -m venv --system-site-packages "$YOLO_VENV"
[[ -x "$YOLO_VENV/bin/python" ]] || fail "Could not create the YOLO virtual environment."

PIP=("$YOLO_VENV/bin/python" -m pip --disable-pip-version-check --default-timeout=100 --retries 10)
retry 3 "${PIP[@]}" install --upgrade pip
retry 3 "${PIP[@]}" install "numpy==1.26.4"

if ! "$YOLO_VENV/bin/python" -c "import torch, torchvision" 2>/dev/null; then
    info "Installing PyTorch (CPU build)"
    retry 2 "${PIP[@]}" install torch torchvision --index-url https://download.pytorch.org/whl/cpu \
        || { warn "CPU wheel index failed; falling back to PyPI build (larger download)"
             retry 3 "${PIP[@]}" install torch torchvision; }
fi

info "Installing Ultralytics, OpenCV and Pillow in the YOLO environment"
retry 3 "${PIP[@]}" install "numpy==1.26.4" "opencv-python==4.10.0.84" pillow ultralytics

# torch pulls a new setuptools into the venv. Because the venv is linked into system
# Python, that copy would override the one colcon needs (colcon requires < 80).
"${PIP[@]}" uninstall -y setuptools wheel pkg_resources >/dev/null 2>&1 || true

# ------------------------------------------------------------------------------
# 11. LINK THE YOLO ENV INTO ROS'S PYTHON (so run_all.sh works unchanged)
# ------------------------------------------------------------------------------
# ROS nodes start with /usr/bin/python3, not the venv. A .pth file adds the venv's
# site-packages so "from ultralytics import YOLO" works with no activation.
info "Linking the YOLO environment into system Python"

YOLO_SITE="$("$YOLO_VENV/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')"
[[ -d "$YOLO_SITE" ]] || fail "YOLO site-packages not found: $YOLO_SITE"
sudo mkdir -p "$(dirname "$PTH_FILE")"
echo "$YOLO_SITE" | sudo tee "$PTH_FILE" >/dev/null

info "Verifying YOLO with the SAME Python that ROS uses"
/usr/bin/python3 - <<'PY'
import numpy, cv2, scipy, torch, ultralytics
print("NumPy       :", numpy.__version__)
print("OpenCV      :", cv2.__version__)
print("SciPy       :", scipy.__version__)
print("torch       :", torch.__version__)
print("Ultralytics :", ultralytics.__version__)
if not numpy.__version__.startswith("1.26."):
    raise SystemExit("ERROR: unexpected NumPy version in ROS python.")
print("YOLO is importable from ROS python.")
PY

# ------------------------------------------------------------------------------
# 12. YOLOv8n MODEL WEIGHTS
# ------------------------------------------------------------------------------
info "Checking the YOLOv8n model"
cd "$WS"
if [[ ! -f "$WS/yolov8n.pt" && -f "$HOME/yolov8n.pt" ]]; then
    cp "$HOME/yolov8n.pt" "$WS/yolov8n.pt"
fi
if [[ ! -s "$WS/yolov8n.pt" ]]; then
    info "Downloading yolov8n.pt"
    retry 3 curl -fL --max-time 300 -o "$WS/yolov8n.pt.part" "$YOLO_MODEL_URL" \
        && mv "$WS/yolov8n.pt.part" "$WS/yolov8n.pt" \
        || { rm -f "$WS/yolov8n.pt.part"
             "$YOLO_VENV/bin/python" -c "from ultralytics import YOLO; YOLO('yolov8n.pt')"; }
fi
[[ -s "$WS/yolov8n.pt" ]] || fail "yolov8n.pt could not be downloaded."
# Quick load test so a corrupt download is caught now, not at demo time.
"$YOLO_VENV/bin/python" -c "from ultralytics import YOLO; YOLO('$WS/yolov8n.pt'); print('YOLO model loads OK')"

# ------------------------------------------------------------------------------
# 13. OPTIONAL: BACKEND VENVS (FastAPI / Groq)   -> bash setup_env.sh --with-backends
# ------------------------------------------------------------------------------
if (( WITH_BACKENDS )); then
    for d in backend ai_backend; do
        if [[ -f "$WS/$d/requirements.txt" ]]; then
            info "Setting up $d environment"
            [[ -d "$WS/$d/.venv" ]] || python3 -m venv "$WS/$d/.venv"
            retry 3 "$WS/$d/.venv/bin/python" -m pip --disable-pip-version-check install --upgrade pip
            retry 3 "$WS/$d/.venv/bin/python" -m pip --disable-pip-version-check install -r "$WS/$d/requirements.txt"
            [[ -f "$WS/$d/.env" || ! -f "$WS/$d/.env.example" ]] || cp "$WS/$d/.env.example" "$WS/$d/.env"
        fi
    done
fi

# ------------------------------------------------------------------------------
# 14. BUILD THE ROS WORKSPACE
# ------------------------------------------------------------------------------
info "Building the workspace with colcon"
cd "$WS"
export TURTLEBOT3_MODEL=waffle
export ROS_DOMAIN_ID="$ROS_DOMAIN"
source_ros

# A previous FAILED build leaves stale CMake caches (e.g. "NumPy not found").
# Start clean unless a full build already exists.
if [[ ! -d "$WS/install/turtlebot3_msgs" || ! -d "$WS/install/vision_perception" ]]; then
    rm -rf "$WS/build" "$WS/install" "$WS/log"
fi

# Build with the plain system Python: temporarily hide the YOLO .pth link so the
# venv can never influence the compilation. It is restored right after.
PTH_HIDDEN=0
if [[ -f "$PTH_FILE" ]]; then sudo mv "$PTH_FILE" "$PTH_FILE.off"; PTH_HIDDEN=1; fi

# Tell the C compiler where NumPy's headers are, independent of what CMake detects
# (gcc reads CPATH). Also point CMake at the exact interpreter and header folder.
NP_INC="$(python3 -c 'import numpy; print(numpy.get_include())')"
export CPATH="$NP_INC${CPATH:+:$CPATH}"
info "NumPy include folder for the build: $NP_INC"

set +e
colcon build --symlink-install \
    --cmake-args \
        -DPython3_EXECUTABLE=/usr/bin/python3 \
        -DPython3_NumPy_INCLUDE_DIR="$NP_INC"
BUILD_RC=$?
set -e

if (( BUILD_RC != 0 )); then
    warn "Build failed - diagnostics (send these if you need help):"
    echo "  python3         : $(command -v python3)"
    echo "  CPATH           : $CPATH"
    echo "  header present  : $(ls "$NP_INC/numpy/ndarrayobject.h" 2>&1)"
    for pkg in turtlebot3_msgs dynamixel_sdk_custom_interfaces; do
        grep -iE "numpy|Python3_EXECUTABLE" "$WS/build/$pkg/CMakeCache.txt" 2>/dev/null | head -8 | sed "s/^/  [$pkg] /"
    done
fi

if (( PTH_HIDDEN )); then sudo mv "$PTH_FILE.off" "$PTH_FILE"; fi
(( BUILD_RC == 0 )) || fail "colcon build failed (see the errors above)."

[[ -f "$WS/install/setup.bash" ]] || fail "Build finished but install/setup.bash is missing."

# ------------------------------------------------------------------------------
# 15. SHELL CONFIGURATION (~/.bashrc, added once)
# ------------------------------------------------------------------------------
info "Configuring ~/.bashrc"
add_line() { grep -Fqx "$1" "$HOME/.bashrc" 2>/dev/null || echo "$1" >> "$HOME/.bashrc"; }

add_line "source /opt/ros/$ROS_DISTRO/setup.bash"
add_line "if [ -f \"$WS/install/setup.bash\" ]; then source \"$WS/install/setup.bash\"; fi"
add_line "export TURTLEBOT3_MODEL=waffle"
add_line "export ROS_DOMAIN_ID=$ROS_DOMAIN"
add_line 'export PATH="$HOME/.local/bin:$PATH"'

# ------------------------------------------------------------------------------
# 16. FINAL VERIFICATION
# ------------------------------------------------------------------------------
info "Running final verification"
set +u; source "$WS/install/setup.bash"; set -u
for pkg in surveillance_bringup custom_navigation vision_perception turtlebot3_gazebo nav2_bringup rosbridge_server; do
    ros2 pkg prefix "$pkg" >/dev/null 2>&1 || fail "ROS package not found after build: $pkg"
    echo "  [ok] $pkg"
done
bash "$0" --check

# ------------------------------------------------------------------------------
# 17. DONE
# ------------------------------------------------------------------------------
cat <<EOF

============================================================
 SURVEILLANCE ROBOT SETUP COMPLETED SUCCESSFULLY
============================================================
 OS / ROS      : Ubuntu 24.04 / ROS 2 Jazzy (Gazebo Harmonic)
 Robot         : TurtleBot3 waffle   |  ROS_DOMAIN_ID=$ROS_DOMAIN
 Workspace     : $WS
 YOLO env      : $YOLO_VENV (auto-linked; NO activation needed)
 YOLO model    : $WS/yolov8n.pt

 Next steps:
   1. Open a NEW terminal (loads ~/.bashrc).
   2. cd $WS && ./run_all.sh            (HEADLESS=1 ./run_all.sh for no window)
   3. Verify any time:  bash $WS/setup_env.sh --check
============================================================
EOF