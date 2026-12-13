/// The original (or the display rendition) the viewer shows, fetched once and
/// decoded from the same bytes for the screen and whole (issue #343).
///
/// The viewer decodes a picture at the size it fills the screen with, and
/// whole only where it is zoomed beyond that. Under the engine's
/// `NetworkImage` every decode was a download of its own — zooming in fetched
/// the original a second time. Here the bytes are fetched through the
/// [VAlbumClient] and kept by the [ViewerPictureBytes] for as long as the
/// viewer holds the picture, so both decodes read the same download.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'client.dart';

/// The original or the display rendition at [url], fetched through [client]
/// and decoded whole; the viewer's screen-sized decode is a [ResizeImage]
/// over it (issue #343).
@immutable
class ViewerImage extends ImageProvider<ViewerImage> {
  /// The transport the bytes are fetched over, with its identity.
  final VAlbumClient client;

  /// The address of the bytes: the original, or `?type=display`.
  final String url;

  const ViewerImage(this.client, this.url);

  /// The key of the bytes in [viewerPictureBytes].
  ViewerBytesKey get bytesKey => (client: client, url: url);

  @override
  Future<ViewerImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ViewerImage>(this);

  @override
  ImageStreamCompleter loadImage(
    ViewerImage key,
    ImageDecoderCallback decode,
  ) =>
      MultiFrameImageStreamCompleter(
        codec: key._load(decode),
        scale: 1.0,
        debugLabel: key.url,
        informationCollector: () => [ErrorDescription("Picture: ${key.url}")],
      );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    Uint8List bytes;
    try {
      bytes = await viewerPictureBytes.fetch(
          bytesKey, () => client.pictureBytes(url));
    } catch (error) {
      // As `NetworkImage` did: the failed stream is not kept, so that the
      // next build asks again — the re-ask of a picture not made yet (issue
      // #258) included. Told in a microtask, because a failure answered at
      // once comes before the cache has even stored the stream.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
    if (bytes.isEmpty) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      throw StateError("The picture at $url is empty.");
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  /// The same picture: the same address on the same server with the same
  /// identity, as a [ThumbnailImage] (`thumbnails.dart`) is.
  @override
  bool operator ==(Object other) =>
      other is ViewerImage &&
      other.url == url &&
      other.client.dataUrl == client.dataUrl &&
      other.client.token == client.token &&
      other.client.shared == client.shared;

  @override
  int get hashCode =>
      Object.hash(url, client.dataUrl, client.token, client.shared);

  @override
  String toString() => "ViewerImage($url)";
}

/// A key of the [viewerPictureBytes]: the [VAlbumClient] by identity and the
/// address, as a thumbnail's bytes are keyed (`thumbnailBytesKey`).
typedef ViewerBytesKey = ({VAlbumClient client, String url});

/// The encoded bytes of the pictures the viewer holds (issue #343).
///
/// A picture is kept while somebody [hold]s it, and only then: the viewer
/// holds the shown picture and its two neighbours — the ones it pins decoded
/// (issue #148) — and lets go of each as it pages out of reach, so paging
/// through a thousand photos keeps three. That bounds what is kept to the
/// compressed size of three pictures per open viewer: some 10 MB for a 24 MP
/// JPEG, about 30 MB in all, where the viewer used to hold the three decoded
/// whole — 288 MB. A picture nobody holds is handed to the decode that asked
/// for it and not kept.
///
/// A download already on its way is shared, so the prefetch and the page
/// asking at once cost one. A failure is never kept: the next decode asks
/// again.
class ViewerPictureBytes {
  final Map<ViewerBytesKey, Uint8List> _bytes = <ViewerBytesKey, Uint8List>{};

  final Map<ViewerBytesKey, Future<Uint8List>> _pending =
      <ViewerBytesKey, Future<Uint8List>>{};

  /// How many times each picture is held, see [hold].
  final Map<ViewerBytesKey, int> _holds = <ViewerBytesKey, int>{};

  int _size = 0;

  /// Counts [clear]s, so that a download that started before one is not kept
  /// after it.
  int _generation = 0;

  /// The number of bytes kept.
  int get size => _size;

  /// The number of pictures kept.
  int get length => _bytes.length;

  /// Whether the bytes of [key] are kept.
  bool contains(ViewerBytesKey key) => _bytes.containsKey(key);

  /// Keeps the bytes of [key] from now on, until it is [release]d as often.
  void hold(ViewerBytesKey key) => _holds[key] = (_holds[key] ?? 0) + 1;

  /// Lets go of one [hold] of [key]; the last one drops its bytes.
  void release(ViewerBytesKey key) {
    var count = (_holds[key] ?? 0) - 1;
    if (count > 0) {
      _holds[key] = count;
      return;
    }
    _holds.remove(key);
    var bytes = _bytes.remove(key);
    if (bytes != null) {
      _size -= bytes.length;
    }
  }

  /// The bytes of [key]: kept ones at once, else those of the download on its
  /// way, else those [download] answers — kept where [key] is held.
  Future<Uint8List> fetch(
    ViewerBytesKey key,
    Future<Uint8List> Function() download,
  ) {
    var kept = _bytes[key];
    if (kept != null) {
      return SynchronousFuture<Uint8List>(kept);
    }
    var pending = _pending[key];
    if (pending != null) {
      return pending;
    }
    var generation = _generation;
    var future = download().then((bytes) {
      if (generation == _generation) {
        _pending.remove(key);
        if (_holds.containsKey(key) && bytes.isNotEmpty) {
          _bytes[key] = bytes;
          _size += bytes.length;
        }
      }
      return bytes;
    }, onError: (Object error, StackTrace stack) {
      if (generation == _generation) {
        _pending.remove(key);
      }
      Error.throwWithStackTrace(error, stack);
    });
    _pending[key] = future;
    return future;
  }

  /// Forgets every picture and every download on its way; what is held stays
  /// held and is fetched anew when it is decoded next.
  void clear() {
    _bytes.clear();
    _pending.clear();
    _size = 0;
    _generation++;
  }
}

/// The one [ViewerPictureBytes] every [ViewerImage] loads through.
final ViewerPictureBytes viewerPictureBytes = ViewerPictureBytes();
