/// The maker and model of an Android phone, backed by `device_info_plus`
/// (issue #346).
///
/// Reached only through `platform_io.dart`, and only after the platform was
/// checked: a desktop names itself by its host name, which `dart:io` gives
/// without a plugin, and the web build never sees this file.
library;

import 'package:device_info_plus/device_info_plus.dart';

import 'device_name.dart';

/// The name of this Android phone, see [androidDeviceName].
Future<String?> androidPhoneName() async {
  var info = await DeviceInfoPlugin().androidInfo;
  return androidDeviceName(info.manufacturer, info.model);
}
