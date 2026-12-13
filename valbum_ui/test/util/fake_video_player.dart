/// A [VideoPlayerPlatform] for widget tests: no platform channel, no network.
///
/// Shared by every test that drives a [VideoView] or a [VideoTeaser] — the
/// video tests of issue #59/#73 and the renditions and teasers of issue #75.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A [VideoPlayerPlatform] that answers without any platform channel.
///
/// Only the calls [VideoPlayerController] makes are implemented; the video
/// itself is a 100x100 clip of one second unless a test says otherwise. Modelled after the fake the
/// `video_player` package uses in its own tests.
class FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  /// The data sources the controllers were created for, in order.
  final List<DataSource> dataSources = <DataSource>[];

  /// The platform calls made, in order (`play`, `pause`, ...).
  final List<String> calls = <String>[];

  /// Whether creating a player reports an error instead of a video.
  bool failInit = false;

  /// The error a failing player reports, see [failInit].
  PlatformException initError =
      PlatformException(code: "VideoError", message: "Cannot open video");

  /// Whether the video surface takes a pointer for itself, as the player's
  /// platform view does on the web: there it is in the hit test and wins the
  /// gesture arena over every recognizer above it (issue #271).
  bool surfaceTakesPointer = false;

  /// How often the video surface took a tap, see [surfaceTakesPointer].
  int surfaceTaps = 0;

  /// How long the video of a created player is (one second unless a test
  /// says otherwise).
  Duration videoDuration = const Duration(seconds: 1);

  /// The size of the frames of a created player.
  Size videoSize = const Size(100, 100);

  /// Where every player stands when it is asked (issue #285): the moment a
  /// paused player shows.
  Duration position = Duration.zero;

  /// The ids of the players disposed, in order.
  final List<int> disposedIds = <int>[];

  /// Whether a created player says nothing at all — neither a video nor an
  /// error — which is the silent failure of issue #184.
  bool neverInit = false;

  final Map<int, StreamController<VideoEvent>> _streams =
      <int, StreamController<VideoEvent>>{};
  int _nextPlayerId = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    calls.add("create");
    dataSources.add(options.dataSource);
    var playerId = _nextPlayerId++;
    var stream = StreamController<VideoEvent>();
    _streams[playerId] = stream;
    if (neverInit) {
      // Nothing: the player neither starts nor fails.
    } else if (failInit) {
      stream.addError(initError);
    } else {
      stream.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          size: videoSize,
          duration: videoDuration,
        ),
      );
    }
    return playerId;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _streams[playerId]!.stream;

  /// The id of the player created last, `-1` before the first.
  int get lastPlayerId => _nextPlayerId - 1;

  /// Reports that the player [playerId] has played to its end, as a platform
  /// does; nothing where that player is already gone.
  void complete(int playerId) {
    _streams[playerId]?.add(VideoEvent(eventType: VideoEventType.completed));
  }

  @override
  Future<void> dispose(int playerId) async {
    calls.add("dispose");
    disposedIds.add(playerId);
    await _streams.remove(playerId)?.close();
  }

  @override
  Future<void> play(int playerId) async => calls.add("play");

  @override
  Future<void> pause(int playerId) async => calls.add("pause");

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add("setLooping");

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add("setVolume");

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      calls.add("setPlaybackSpeed");

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      calls.add("seekTo");

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) {
    const surface = SizedBox.expand(key: Key("fake-video-surface"));
    if (!surfaceTakesPointer) {
      return surface;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => surfaceTaps++,
      onLongPress: () {},
      onSecondaryTapUp: (_) {},
      child: surface,
    );
  }
}
