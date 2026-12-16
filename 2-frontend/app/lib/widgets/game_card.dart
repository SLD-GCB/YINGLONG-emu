import 'dart:io';

import 'package:flutter/material.dart';

import '../models/game_entry.dart';
import '../theme/app_theme.dart';

/// 游戏卡片：图标 + 名称 + 版本 + 更新/DLC/补丁徽标。
Offset? _menuAnchor;
class GameCard extends StatelessWidget {
  const GameCard({
    super.key,
    required this.game,
    required this.onPlay,
    required this.onOpenFolder,
    required this.onSettings,
    required this.onDetails,
    required this.onMods,
  });

  final GameEntry game;
  final VoidCallback onPlay;
  final VoidCallback onOpenFolder;
  final VoidCallback onSettings;
  final VoidCallback onDetails;
  final VoidCallback onMods;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onDoubleTap: onPlay,
      onSecondaryTapDown: (details) => _menuAnchor = details.globalPosition,
      onSecondaryTap: () => _showContextMenu(context, _menuAnchor),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.surfaceAlt),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _cover(context)),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    game.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: AppTheme.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          game.displayVersion.isEmpty ? 'v?' : game.displayVersion,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                      ),
                      if (game.hasUpdate) _badge('更新', const Color(0xFF3E8E5A)),
                      if (game.hasDlc) _badge('DLC', const Color(0xFF8E6B3E)),
                      if (game.hasMods) _badge('补丁', const Color(0xFF6B4F8E)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cover(BuildContext context) {
    if (game.iconPath != null) {
      return Image.file(
        File(game.iconPath!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    }
    return _placeholder(context);
  }

  Widget _placeholder(BuildContext context) {
    return Container(
      color: AppTheme.surfaceAlt,
      alignment: Alignment.center,
      child: Text(
        game.name.isEmpty ? '?' : game.name.substring(0, 1),
        style: TextStyle(fontSize: 40, color: AppTheme.textSecondary),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(text, style: const TextStyle(fontSize: 9, color: Colors.white)),
    );
  }

  void _showContextMenu(BuildContext context, Offset? anchor) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = anchor ?? overlay.size.center(Offset.zero);
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        overlay.size.width - position.dx,
        overlay.size.height - position.dy,
      ),
      items: const [
        PopupMenuItem(value: 'play', child: Text('启动游戏')),
        PopupMenuItem(value: 'details', child: Text('游戏详情')),
        PopupMenuItem(value: 'settings', child: Text('游戏设置')),
        PopupMenuItem(value: 'mods', child: Text('补丁 / 金手指')),
        PopupMenuItem(value: 'folder', child: Text('打开所在文件夹')),
      ],
    ).then((value) {
      if (value == 'play') onPlay();
      if (value == 'details') onDetails();
      if (value == 'settings') onSettings();
      if (value == 'mods') onMods();
      if (value == 'folder') onOpenFolder();
    });
  }
}
