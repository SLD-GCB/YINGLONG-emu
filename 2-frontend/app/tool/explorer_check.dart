import 'dart:io';

Future<void> main(List<String> args) async {
  final path = args.isNotEmpty ? args.first : r'C:\Windows';
  try {
    final process = await Process.run('explorer.exe', ['/select,$path']);
    print('run exit=${process.exitCode} out=${process.stdout}');
  } catch (e) {
    print('run failed: $e');
  }
  try {
    final started = await Process.start('explorer.exe', [path], mode: ProcessStartMode.detached);
    print('detached started pid=${started.pid}');
  } catch (e) {
    print('start failed: $e');
  }
}
