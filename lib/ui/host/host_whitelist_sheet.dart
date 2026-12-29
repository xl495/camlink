import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/screen_cast_bridge.dart';
import '../../state/host_session_controller.dart';

/// Bottom sheet allowing the Host user to pick exactly which installed apps
/// (system OEM camera, Leica/Xiaomi/Vivo/OPPO camera, BeautyCam, ProShot, etc.)
/// are permitted to be screen-cast to the Viewer phone. Switching to any other
/// app triggers instant privacy black-out + remote touch lock!
class HostWhitelistSheet extends ConsumerStatefulWidget {
  const HostWhitelistSheet({super.key});

  @override
  ConsumerState<HostWhitelistSheet> createState() => _HostWhitelistSheetState();
}

class _HostWhitelistSheetState extends ConsumerState<HostWhitelistSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HostSessionState state = ref.watch(hostSessionProvider);
    final HostSessionController controller =
        ref.read(hostSessionProvider.notifier);

    final List<InstalledAppItem> filtered = state.installedApps.where(
      (InstalledAppItem app) {
        if (_query.isEmpty) return true;
        final String q = _query.toLowerCase();
        return app.label.toLowerCase().contains(q) ||
            app.packageName.toLowerCase().contains(q);
      },
    ).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.82,
      decoration: const BoxDecoration(
        color: Color(0xFF141821),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '投屏应用白名单（隐私保护）',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '仅下方勾选的应用允许投屏，切到微信/桌面/其他 App 自动黑屏防泄密',
                      style: TextStyle(
                        color: Color(0xFF98A0B3),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: controller.selectOnlyCameraAppsInWhitelist,
                child: const Text(
                  '仅选相机',
                  style: TextStyle(
                    color: Color(0xFFFFD60A),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchCtrl,
            onChanged: (String v) => setState(() => _query = v.trim()),
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: '搜索应用名称或包名（如 相机、美颜、轻颜...）',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
              prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54),
              filled: true,
              fillColor: const Color(0xFF1D2331),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '已允许 ${state.whitelistedPackages.length} 个应用投屏（共扫描到 ${state.installedApps.length} 个应用）',
            style: const TextStyle(
              color: Color(0xFF30D158),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      '未匹配到应用',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, int index) {
                      final InstalledAppItem app = filtered[index];
                      final bool checked =
                          state.whitelistedPackages.contains(app.packageName);
                      return CheckboxListTile(
                        value: checked,
                        activeColor: const Color(0xFF30D158),
                        checkColor: Colors.black,
                        tileColor: const Color(0xFF1A202D),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: checked
                                ? const Color(0xFF30D158).withValues(alpha: 0.5)
                                : Colors.transparent,
                          ),
                        ),
                        title: Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                app.label,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (app.isCameraApp) ...<Widget>[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFD60A)
                                      .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  '推荐相机',
                                  style: TextStyle(
                                    color: Color(0xFFFFD60A),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          app.packageName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 11,
                          ),
                        ),
                        onChanged: (_) =>
                            controller.toggleAppInWhitelist(app.packageName),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
