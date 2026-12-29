import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/screen_cast_bridge.dart';
import '../../state/host_session_controller.dart';
import '../../theme/cam_tokens.dart';
import '../widgets/cam_widgets.dart';

class HostWhitelistSheet extends ConsumerStatefulWidget {
  const HostWhitelistSheet({super.key});

  @override
  ConsumerState<HostWhitelistSheet> createState() => _HostWhitelistSheetState();
}

class _HostWhitelistSheetState extends ConsumerState<HostWhitelistSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  static const List<Color> _avatarPalette = <Color>[
    Color(0xFF2E6AF6),
    Color(0xFFE04F5F),
    Color(0xFF2A9D8F),
    Color(0xFFD97706),
    Color(0xFF7C3AED),
    Color(0xFF0891B2),
  ];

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

    final List<InstalledAppItem> cameraApps =
        filtered.where((a) => a.isCameraApp).toList();
    final List<InstalledAppItem> otherApps =
        filtered.where((a) => !a.isCameraApp).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: CamColors.sheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: CamColors.edgeHighlight)),
      ),
      child: Column(
        children: <Widget>[
          const CamSheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 14, 10),
            child: Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    '白名单应用',
                    style: TextStyle(
                      color: CamColors.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: CamColors.amber),
                  onPressed: controller.selectOnlyCameraAppsInWhitelist,
                  child: const Text(
                    '仅选相机',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),

          // Recessed Search Input
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (String v) => setState(() => _query = v.trim()),
              style: CamText.body,
              decoration: InputDecoration(
                hintText: '搜索应用名或包名',
                hintStyle: const TextStyle(color: CamColors.text3, fontSize: 14),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: CamColors.text3,
                  size: 19,
                ),
                filled: true,
                fillColor: CamColors.recessed,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                enabledBorder: OutlineInputBorder(
                  borderRadius: CamRadius.md,
                  borderSide: const BorderSide(color: Color(0x12FFFFFF)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: CamRadius.md,
                  borderSide: const BorderSide(color: CamColors.amber),
                ),
              ),
            ),
          ),

          // Grouped App List
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text('未匹配到应用', style: CamText.caption),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    children: <Widget>[
                      if (cameraApps.isNotEmpty) ...<Widget>[
                        const Padding(
                          padding: EdgeInsets.fromLTRB(8, 8, 8, 4),
                          child: Text('相机与影像应用', style: CamText.micro),
                        ),
                        ...cameraApps.map(
                          (a) => _buildAppTile(
                            a,
                            state.whitelistedPackages.contains(a.packageName),
                            controller,
                          ),
                        ),
                      ],
                      if (otherApps.isNotEmpty) ...<Widget>[
                        const Padding(
                          padding: EdgeInsets.fromLTRB(8, 14, 8, 4),
                          child: Text('其他已安装应用', style: CamText.micro),
                        ),
                        ...otherApps.map(
                          (a) => _buildAppTile(
                            a,
                            state.whitelistedPackages.contains(a.packageName),
                            controller,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),

          // Pinned Footer
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: CamColors.line)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: CamText.caption,
                      children: <InlineSpan>[
                        const TextSpan(text: '已选 '),
                        TextSpan(
                          text: '${state.whitelistedPackages.length}',
                          style: CamText.monoLg.copyWith(
                            fontSize: 18,
                            color: CamColors.amber,
                          ),
                        ),
                        const TextSpan(text: ' 个应用'),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 146,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: CamColors.amber,
                      foregroundColor: CamColors.onAmber,
                      shape: const RoundedRectangleBorder(
                        borderRadius: CamRadius.md,
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('完成', style: CamText.button),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppTile(
    InstalledAppItem app,
    bool checked,
    HostSessionController controller,
  ) {
    final Color bg =
        _avatarPalette[app.packageName.hashCode.abs() % _avatarPalette.length];
    final String initial = app.label.isNotEmpty
        ? app.label.characters.first.toUpperCase()
        : 'A';

    return InkWell(
      onTap: () => controller.toggleAppInWhitelist(app.packageName),
      borderRadius: CamRadius.md,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: app.isCameraApp ? CamColors.surface3 : bg.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: app.isCameraApp
                      ? CamColors.amber.withValues(alpha: 0.35)
                      : const Color(0x1FFFFFFF),
                ),
              ),
              child: app.isCameraApp
                  ? const Icon(
                      Icons.camera_alt_rounded,
                      color: CamColors.amber,
                      size: 20,
                    )
                  : Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          app.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: CamColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (app.isCameraApp) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: CamColors.amber.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            '推荐相机',
                            style: TextStyle(
                              color: CamColors.amber,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    app.packageName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CamText.micro.copyWith(fontFamily: 'monospace'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Animated amber rounded checkbox matching `.ck`
            AnimatedContainer(
              duration: CamMotion.fast,
              curve: CamMotion.easeOut,
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: checked ? CamColors.amber : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                border: checked
                    ? null
                    : Border.all(
                        color: const Color(0xFF444B58),
                        width: 1.6,
                      ),
              ),
              child: AnimatedScale(
                scale: checked ? 1.0 : 0.3,
                duration: CamMotion.base,
                curve: CamMotion.easeSpring,
                child: Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: checked ? CamColors.onAmber : Colors.transparent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
