import 'dart:io';

File? settingsPath(String filename) {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'];
  if (env['FLUTTER_TEST'] == 'true' || home == null) return null;
  final support =
      Platform.isMacOS ? '$home/Library/Application Support' : env['APPDATA'] ?? '$home/.local/share';
  return File('$support/Pyvis/$filename');
}
