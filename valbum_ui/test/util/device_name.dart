/// The name a test's device gives itself (issue #346).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/device_name.dart';

/// Makes this device name itself [name] for the rest of the running test;
/// `null` is a device that says nothing about itself.
void nameThisDevice(String? name) {
  var before = deviceNameReader;
  deviceNameReader = () async => name;
  addTearDown(() => deviceNameReader = before);
}
