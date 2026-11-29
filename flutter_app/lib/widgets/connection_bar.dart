import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/ros_controller.dart';

class ConnectionBar extends StatefulWidget {
  const ConnectionBar({super.key});

  @override
  State<ConnectionBar> createState() => _ConnectionBarState();
}

class _ConnectionBarState extends State<ConnectionBar> {
  final _url = TextEditingController(text: Config.defaultUrl);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Color _dot(LinkStatus s) {
    switch (s) {
      case LinkStatus.connected:
        return AppColors.teal;
      case LinkStatus.connecting:
        return AppColors.amber;
      case LinkStatus.disconnected:
        return AppColors.red;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ros = context.read<RosController>();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.teal,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.shield_outlined, color: Colors.white),
          ),
          const SizedBox(width: 12),
          const Text(
            'Surveillance Console',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 24),
          ValueListenableBuilder<LinkStatus>(
            valueListenable: ros.status,
            builder: (_, s, __) => Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: _dot(s), shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: ros.statusMessage,
              builder: (_, m, __) => Text(
                m,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ),
          ),
          SizedBox(
            width: 260,
            child: TextField(
              controller: _url,
              decoration: const InputDecoration(labelText: 'rosbridge address'),
              onSubmitted: (v) => ros.connect(v),
            ),
          ),
          const SizedBox(width: 10),
          ValueListenableBuilder<bool>(
            valueListenable: ros.demo,
            builder: (_, demo, __) => ValueListenableBuilder<LinkStatus>(
              valueListenable: ros.status,
              builder: (_, s, __) {
                final active = s != LinkStatus.disconnected;
                return Row(
                  children: [
                    OutlinedButton(
                      onPressed:
                          demo ? ros.stopDemo : (active ? null : ros.startDemo),
                      child: Text(demo ? 'Stop demo' : 'Try demo'),
                    ),
                    if (!demo) ...[
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: () => active
                            ? ros.disconnect()
                            : ros.connect(_url.text),
                        child: Text(active ? 'Disconnect' : 'Connect'),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
