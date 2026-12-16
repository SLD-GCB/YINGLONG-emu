import 'package:flutter/material.dart';

/// 联机大厅（对应 ruzu `multiplayer/lobby.rs` 的界面部分）。
///
/// 房间列表 + 成员列表 + 聊天区；网络实现随后接 ruzu 的 network crate。
class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final List<RoomInfo> _rooms = [
    RoomInfo(name: 'Pokken 对战', host: 'Player1', members: 3, maxMembers: 8, game: '0100B3F000BE2000'),
    RoomInfo(name: 'Splatoon 私房', host: 'Ink', members: 2, maxMembers: 8, game: '01003BC0000A0000'),
  ];

  final List<ChatEntry> _chat = [];
  final TextEditingController _chatInput = TextEditingController();
  RoomInfo? _current;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Text('联机大厅', style: Theme.of(context).textTheme.titleMedium),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _createRoom,
                      icon: const Icon(Icons.add),
                      label: const Text('创建房间'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _todo('加入房间'),
                      icon: const Icon(Icons.login),
                      label: const Text('加入'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: _rooms.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final room = _rooms[index];
                    final selected = room == _current;
                    return ListTile(
                      selected: selected,
                      leading: const Icon(Icons.meeting_room),
                      title: Text(room.name),
                      subtitle: Text('${room.host} · ${room.members}/${room.maxMembers} 人 · ${room.game}'),
                      trailing: TextButton(
                        onPressed: () => setState(() => _current = room),
                        child: Text(selected ? '已选择' : '选择'),
                      ),
                      onTap: () => setState(() => _current = room),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 2,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Row(
                  children: [
                    Text(_current?.name ?? '未选择房间',
                        style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    if (_current != null)
                      IconButton(
                        tooltip: '离开房间',
                        icon: const Icon(Icons.logout),
                        onPressed: () => setState(() => _current = null),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    for (final entry in _chat)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text('${entry.sender}: ${entry.message}',
                              style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _chatInput,
                        enabled: _current != null,
                        decoration: const InputDecoration(
                          hintText: '发送消息',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.send),
                      onPressed: _current != null ? _send : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _send() {
    final text = _chatInput.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _chat.add(ChatEntry(sender: '我', message: text));
      _chatInput.clear();
    });
  }

  void _createRoom() {
    setState(() {
      _rooms.add(RoomInfo(
        name: '新房间 ${_rooms.length + 1}',
        host: '我',
        members: 1,
        maxMembers: 8,
        game: '',
      ));
    });
  }

  void _todo(String action) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$action：等待 network 接入')),
    );
  }
}

class RoomInfo {
  RoomInfo({
    required this.name,
    required this.host,
    required this.members,
    required this.maxMembers,
    required this.game,
  });
  final String name;
  final String host;
  final int members;
  final int maxMembers;
  final String game;
}

class ChatEntry {
  ChatEntry({required this.sender, required this.message});
  final String sender;
  final String message;
}
