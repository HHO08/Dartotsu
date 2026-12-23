import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'PrefManager.dart';
import '../../Logger.dart';

class StorageManager {
  static Future<Directory?> getDirectory({
    String? subPath,
    bool useCustomPath = false,
    bool useSystemPath = true,
  }) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final customPath = useCustomPath ? loadData(PrefName.customPath) : '';
      final isApple = Platform.isIOS || Platform.isMacOS;

      Future<Directory> ensureDir(String path) async {
        final dir = Directory(path.fixSeparator);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      }

      String withAppRoot(String base) =>
          base.endsWith('Dartotsu') ? base : path.join(base, 'Dartotsu');

      if (isApple) {
        return await ensureDir(
          path.join(appDir.path, 'Dartotsu', subPath ?? ''),
        );
      }

      if (Platform.isAndroid) {
        // Only looks: this also runs at startup, for logs and caches. Saving
        // for the user asks first, with [requestPermission].
        if (useSystemPath || !await hasStoragePermission()) {
          final base = withAppRoot(appDir.path);
          return await ensureDir(path.join(base, subPath ?? ''));
        }

        final emulatedRoot = await getEmulatedRoot();

        final basePath = customPath.isNotEmpty
            ? withAppRoot(customPath)
            : withAppRoot(emulatedRoot);

        final target = path.join(basePath, subPath ?? '');
        try {
          final dir = await ensureDir(target);
          final probe = File(path.join(dir.path, '.dartotsu_probe'));
          await probe.writeAsString('');
          try {
            await probe.delete();
          } on PathNotFoundException {
            // Another lookup of this folder deleted it first.
          }
          return dir;
        } catch (e) {
          logger(
            'Storage path $target is not writable ($e), using app storage',
            logLevel: LogLevel.warning,
          );
          return await ensureDir(
            path.join(withAppRoot(appDir.path), subPath ?? ''),
          );
        }
      }

      final base = customPath.isNotEmpty ? customPath : appDir.path;
      return await ensureDir(path.join(withAppRoot(base), subPath ?? ''));
    } catch (e) {
      logger('Error getting directory: $e', logLevel: LogLevel.error);
      return await getApplicationDocumentsDirectory();
    }
  }

  static Future<Directory?> getTmpDirectory() async {
    final defaultDirectory = await getDirectory();
    String dbDir = path.join(defaultDirectory!.path, 'tmp');
    await Directory(dbDir).create(recursive: true);
    return Directory(dbDir);
  }

  static Future<String> getEmulatedRoot() async {
    try {
      final dir = await getExternalStorageDirectory();
      final pathStr = dir?.path ?? '';

      final match = RegExp(r'/storage/emulated/(\d+)/').firstMatch(pathStr);

      return match != null
          ? '/storage/emulated/${match.group(1)}'
          : '/storage/emulated/0';
    } catch (e, st) {
      logError('StorageManager', e, st);
      return '/storage/emulated/0';
    }
  }

  static bool _declined = false;

  /// Asks for storage access before something is saved for the user. After a
  /// refusal it does not ask again until the app restarts.
  static Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return true;
    if (await hasStoragePermission()) return true;
    if (_declined) return false;

    DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    final androidInfo = await deviceInfo.androidInfo;
    final permission = androidInfo.version.sdkInt <= 29
        ? Permission.storage
        : Permission.manageExternalStorage;
    final status = await permission.request();
    _declined = !status.isGranted;
    return status.isGranted;
  }

  static Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) return true;

    DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    final androidInfo = await deviceInfo.androidInfo;
    if (androidInfo.version.sdkInt <= 29) {
      final storagePermission = Permission.storage;
      return await storagePermission.isGranted;
    }

    final manageStoragePermission = Permission.manageExternalStorage;

    return await manageStoragePermission.isGranted;
  }
}

extension StringPathExtension on String {
  String get fixSeparator {
    if (Platform.isWindows) {
      return replaceAll("/", path.separator);
    } else {
      return replaceAll("\\", "/");
    }
  }
}
