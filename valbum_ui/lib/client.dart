import 'dart:async';
import 'dart:convert';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:jsontool/jsontool.dart';

import 'diagnostics.dart';
import 'l10n/app_localizations.dart';
import 'locales.dart';
import 'not_ready.dart';
import 'offline.dart';
import 'platform.dart';
import 'resource.dart';
import 'urls.dart';

/// A failure while talking to the album server.
class VAlbumException implements Exception {
  final String message;

  /// The HTTP status the server answered with, `null` if the server did not
  /// answer at all (a transport failure) or the failure is not a status.
  final int? status;

  /// The address that was asked, where the failure is an answer to one
  /// (issue #176): technical detail for the "Details" line of a failed load,
  /// never the headline, see `load_failure.dart`.
  final String? url;

  /// The server's own reason — the message of the [ErrorInfo] it answered
  /// with — `null` where the answer carried none and [message] had to be
  /// composed from the status.
  final String? reason;

  /// What a personal share link needs before it lets the caller in, `null`
  /// on every other refusal (issue #198): the [ErrorInfo.identify] of the
  /// answer, which `identify_view.dart` turns into the identification card.
  final IdentifyRequired? identify;

  const VAlbumException(
    this.message, {
    this.status,
    this.url,
    this.reason,
    this.identify,
  });

  @override
  String toString() => message;
}

/// A file to be uploaded, decoupled from the file picker implementation.
class UploadFile {
  /// The file name announced to the server.
  final String name;

  /// The number of bytes [openRead] produces.
  final int length;

  /// Opens the contents of the file.
  final Stream<List<int>> Function() openRead;

  /// The SHA-256 hash of the contents, in lower-case hex, `null` while it has
  /// not been computed yet.
  ///
  /// The hash is what makes an upload idempotent: the server compares it with
  /// the contents the target album already holds and stores nothing that is
  /// already there, see [VAlbumClient.uploadNew]. The server hashes what it
  /// receives itself, so this value is an optimisation, never a promise.
  final String? sha256;

  /// The browser's `Blob` of the contents, on the web only, `null` everywhere
  /// else (issue #170).
  ///
  /// Opaque here, because this file is compiled for every platform: only
  /// `browser_upload.dart` knows it for what it is. Where it is set, the file
  /// is hashed by Web Crypto and sent as a part of a browser `FormData`, so
  /// that its bytes never pass through the page's one Dart thread; where it is
  /// not, [openRead] is what is hashed and sent, as on every other platform.
  final Object? blob;

  const UploadFile({
    required this.name,
    required this.length,
    required this.openRead,
    this.sha256,
    this.blob,
  });

  /// The same file, with its contents' hash attached.
  UploadFile withHash(String hash) => UploadFile(
        name: name,
        length: length,
        openRead: openRead,
        sha256: hash,
        blob: blob,
      );
}

/// A file to be taken out of the album (issues #164, #209): what it is called
/// and the two ways to fetch it, of which the platform's [DownloadSaver] picks
/// one.
///
/// Nothing is fetched until a way is taken, and neither way ever holds the
/// whole file: [open] hands the answer over as it arrives, and [address] is a
/// place the browser downloads from by itself.
class DownloadSource {
  /// The name to keep it under: the image's own, or the archive's.
  final String name;

  /// Fetches the file through the client — the bearer in the header — and
  /// answers its contents as a stream, chunk by chunk as they arrive. Throws a
  /// [VAlbumException] with the server's sentence where it refuses.
  final Future<DownloadStream> Function() open;

  /// An address the browser may fetch by itself, without the bearer: a signed
  /// one of issue #185 for an original, a download ticket for an archive.
  final Future<String> Function() address;

  const DownloadSource({
    required this.name,
    required this.open,
    required this.address,
  });
}

/// The contents of a [DownloadSource] as the server sends them.
class DownloadStream {
  /// The bytes, in the chunks they arrive in; listened to once.
  final Stream<List<int>> content;

  /// The media type the server announced, `application/octet-stream` where it
  /// announced none.
  final String contentType;

  /// How long the file is, where the server said so.
  final int? length;

  const DownloadStream({
    required this.content,
    required this.contentType,
    this.length,
  });
}

/// The [UploadedFile.status] of contents that the server has written.
const String uploadStored = "stored";

/// The [UploadedFile.status] of contents the album already held.
const String uploadPresent = "present";

/// The SHA-256 hash of the given contents, in lower-case hex.
///
/// The stream is consumed in chunks, so that hashing a video does not pull the
/// whole file into memory.
Future<String> sha256Of(Stream<List<int>> contents) async {
  var digests = AccumulatorSink<Digest>();
  var input = sha256.startChunkedConversion(digests);
  await for (var chunk in contents) {
    input.add(chunk);
  }
  input.close();
  return digests.events.single.toString();
}

/// What an upload did, see [VAlbumClient.uploadNew].
class UploadSummary {
  /// The number of files the server stored.
  final int stored;

  /// The number of files the server already held, which were not stored again.
  final int present;

  /// Where the contents the server already held are, when that is not the
  /// album the upload was addressed to (issue #118).
  ///
  /// Paths relative to the root of the space, as the server answers them, in
  /// the order they came back and without repetition — a photo that was synced
  /// into the inbox and later moved into an album is *present*, and this is
  /// where it went. Empty when everything that was already there was in the
  /// target album itself, which is what it was before issue #118.
  final List<String> presentIn;

  /// How far the space's hash index had got when the server was asked,
  /// `null` where it keeps none (an older server, or a share link).
  ///
  /// While it is incomplete, a photo in a not-yet-indexed album is not
  /// recognised and would be uploaded a second time; the camera-roll sync
  /// reads this before it transfers anything, see [CameraRollSync].
  final IndexProgress? indexed;

  /// The number of files that never reached the server, see issue #63.
  ///
  /// An upload goes out in batches ([UploadBatching]), and a batch that fails
  /// leaves the batches before it on the server. What is left over is counted
  /// here, so that the user is told both halves of the truth: what arrived,
  /// and what has to be sent again.
  final int remaining;

  /// The files the server refused on their own while it stored the rest of
  /// their batch (issue #186): a format the library does not hold, or a name
  /// it never shows. Each carries the server's own sentence, which names the
  /// file.
  final List<RefusedFile> refused;

  /// The content hashes of the files the server stored, in the order it
  /// answered them (issue #240).
  ///
  /// What a later upload finds an album by when its folder was renamed or
  /// moved: the hash index answers where a photo is now, see
  /// `upload_target.dart`.
  final List<String> storedHashes;

  /// How many files were left out because somebody deleted them from the
  /// library (issue #352), see [VAlbumClient.uploadNew]'s `skipDeleted`.
  final int deleted;

  const UploadSummary({
    required this.stored,
    required this.present,
    this.remaining = 0,
    this.presentIn = const [],
    this.indexed,
    this.deferred = false,
    this.refused = const [],
    this.storedHashes = const [],
    this.deleted = 0,
  });

  /// The number of files the upload was asked to transfer.
  int get total => stored + present + deleted + remaining + refused.length;

  /// The number of files that are on the server now.
  int get onServer => stored + present;

  /// Whether everything that was asked for arrived.
  bool get complete => remaining == 0;

  /// Whether the server's hash index was still being built (issue #118).
  bool get indexing {
    var progress = indexed;
    return progress != null && progress.done < progress.total;
  }

  /// Whether nothing was transferred *because* the index is incomplete, see
  /// [VAlbumClient.uploadNew] and issue #118.
  ///
  /// Not a failure and not a refusal: the caller asked to wait for the index,
  /// and the server is not ready to say which of these photos it already has.
  final bool deferred;

  /// What the user is told about the upload.
  ///
  /// Both counts are named: a sync that transfers nothing because everything
  /// is already there must not look like a sync that did nothing. Where the
  /// photos that were already there are somewhere else in the library, the
  /// sentence says where — that is the whole answer to "why did this upload
  /// nothing?", see issue #118.
  ///
  /// A file the server refused is named with the server's own reason, behind
  /// the counts (issue #186).
  String messageOf(AppLocalizations l10n) {
    var summary = l10n.uploadSummary(stored, present);
    if (presentIn.isNotEmpty) {
      summary = "$summary ${l10n.alreadyInLibrary(presentIn.join(", "))}";
    }
    if (refused.isNotEmpty) {
      var reasons = refused
          .map((file) => file.reason.isEmpty ? file.name : file.reason)
          .join(" ");
      summary = "$summary ${l10n.uploadNotTaken(reasons, refused.length)}";
    }
    return summary;
  }
}

/// The extensions (lower case) a server built before issue #186 takes; it
/// refuses a batch holding anything else with a bare 415, see
/// [VAlbumClient.uploadAnswer].
const Set<String> olderServerExtensions = {"jpg", "jpeg", "png", "mp4"};

/// The lower-case extension of [name], `""` where it has none.
String extensionOf(String name) {
  var dot = name.lastIndexOf(".");
  return dot < 0 ? "" : name.substring(dot + 1).toLowerCase();
}

/// The extensions (lower case) of the pictures the viewer shows by the
/// server's display rendition rather than by their original: HEIC/HEIF
/// (issue #186), AVIF and JPEG XL (issue #193) — `CodedPictures.EXTENSIONS`
/// on the server.
///
/// An AVIF is among them although every current browser decodes it: the
/// viewer is not an `<img>` but Flutter's own codec, which decodes no AVIF on
/// Android, iOS or the desktop, and on the web only where the browser lends
/// it its `ImageDecoder` (Chromium); a JPEG XL is decoded by Safari alone.
const Set<String> displayRenditionExtensions = {"heic", "heif", "avif", "jxl"};

/// The extensions of the raw photographs the server takes (issue #191,
/// `PreviewCache.RAW_EXTENSIONS`).
const Set<String> rawExtensions = {
  "dng",
  "cr2",
  "cr3",
  "nef",
  "arw",
  "orf",
  "rw2",
  "raf",
};

/// Whether [name] is a raw photograph (issue #191): no browser and no app
/// decoder shows one, so the viewer shows the server's display rendition of
/// the JPEG preview it carries, as for a HEIC.
bool isRawName(String name) => rawExtensions.contains(extensionOf(name));

/// Whether the original of [name] needs the server's display rendition
/// (`?type=display`) to be shown: a picture of [displayRenditionExtensions]
/// (#186, #193) or a raw (#191).
bool needsDisplayRendition(String name) =>
    displayRenditionExtensions.contains(extensionOf(name)) || isRawName(name);

/// The greatest number of files one request carries, see [UploadBatching].
const int uploadBatchFiles = 25;

/// The greatest number of bytes one request carries, see [UploadBatching].
const int uploadBatchBytes = 100 * 1024 * 1024;

/// How many files, and how many bytes, go into one request (issue #63).
///
/// A hundred photos in a single streamed multipart body is one socket that has
/// to stay open for many minutes; Android's Doze closes it as soon as the
/// screen locks, and the whole transfer is lost. Bounded batches make the loss
/// bounded too: what a batch delivered stays delivered, and only the rest is
/// sent again.
///
/// The same bound is what the camera-roll sync files its batches by, see
/// [split]: one mechanism, used by the explicit upload and by the sync.
class UploadBatching {
  /// The greatest number of items one batch holds.
  final int maxFiles;

  /// The greatest number of bytes one batch holds, unless a single item is
  /// bigger than that — an item is never split.
  final int maxBytes;

  const UploadBatching({
    this.maxFiles = uploadBatchFiles,
    this.maxBytes = uploadBatchBytes,
  });

  /// The bound the app uploads with.
  static const UploadBatching standard = UploadBatching();

  /// Splits [items] into batches, in order, by both bounds.
  ///
  /// Whichever bound is reached first ends the batch. An item larger than
  /// [maxBytes] forms a batch of its own rather than being dropped or split.
  List<List<T>> split<T>(List<T> items, int Function(T item) lengthOf) {
    var batches = <List<T>>[];
    var batch = <T>[];
    var bytes = 0;
    for (var item in items) {
      var length = lengthOf(item);
      if (batch.isNotEmpty &&
          (batch.length >= maxFiles || bytes + length > maxBytes)) {
        batches.add(batch);
        batch = <T>[];
        bytes = 0;
      }
      batch.add(item);
      bytes += length;
    }
    if (batch.isNotEmpty) {
      batches.add(batch);
    }
    return batches;
  }
}

/// What a lost connection is called on the screen, see
/// [interruptedUploadMessage].
String uploadConnectionLost(AppLocalizations l10n) => l10n.uploadConnectionLost;

/// What the user is told about an upload that stopped halfway (issue #63).
///
/// Plain words, and the raw exception is not among them: a `ClientException`
/// naming a broken pipe says nothing to the person holding the phone. What
/// they need to know is how much arrived, how much did not, and that sending
/// the rest again costs nothing — the server stores no photo twice, see
/// [VAlbumClient.uploadNew]. The exception itself is in the diagnostics log,
/// where it belongs, see [DiagnosticsLog].
String interruptedUploadMessage(
  AppLocalizations l10n, {
  required String cause,
  required int onServer,
  required int total,
  required int remaining,
}) =>
    "$cause: ${l10n.uploadInterruptedCounts(total, onServer, remaining)}";

/// An upload that stopped after some of its batches had arrived, see
/// [VAlbumClient.uploadNew] and issue #63.
///
/// Carries what arrived: the view shows [message] and reloads the album, so
/// that the photos that did make it are on the screen.
class UploadInterrupted extends VAlbumException {
  /// What the upload achieved before it stopped.
  final UploadSummary summary;

  /// What stopped it, for the log, never for the screen.
  final Object cause;

  UploadInterrupted({
    required this.summary,
    required this.cause,
    required String message,
  }) : super(message);
}

/// What a cancelled upload is refused with, see [VAlbumClient.uploadFiles].
///
/// A cancellation is a refusal like any other, and refusals speak: the user
/// pressed the button, and the screen says what came of it rather than falling
/// silent or — worse — claiming success for a body that was cut in half.
String uploadCancelledMessage(AppLocalizations l10n) => l10n.uploadCancelled;

/// What the dialog says while the server is asked what it already holds.
String uploadAskingMessage(AppLocalizations l10n) => l10n.uploadAsking;

/// What the dialog says once the body is handed over and the server's answer
/// is still outstanding, see issue #59.
///
/// This is the whole of the bug that was reported: the dialog counted the read
/// from local storage, reached 100 % and closed itself while the bytes were
/// still in flight, so the upload looked like it had happened and the album
/// looked like it had refused it.
String uploadWaitingMessage(AppLocalizations l10n) => l10n.uploadWaiting;

/// What the dialog says while the images are on their way (issue #70).
///
/// The one measurement the person can check against what they picked: images.
/// Not batches, not bytes, not requests — the report of #70 was that two
/// different numbers were counted at once while the wheel only spun.
///
/// The count is of images *sent* (issue #194), [UploadProgress.imagesSent],
/// and the line says so: an image whose bytes are out is not yet confirmed by
/// the server, and "uploaded" would claim that it is.
String uploadImageCountMessage(AppLocalizations l10n, int done, int total) =>
    l10n.uploadImageCount(total, done);

/// How many of the files of one request have fully gone out, once [sent] of
/// the request's [total] bytes are (issue #194).
///
/// The files are sent in the order of [lengths]. The multipart overhead — the
/// boundaries and the part headers — is *apportioned*: [sent] is scaled onto
/// the files' own bytes by `sum(lengths) / total`, so a file counts once the
/// same share of the body is out as its end is of the files' bytes. That is
/// not exact to the byte (a part's header goes out before its file), and need
/// not be — the author's decision was "the count sent is sufficient" — but it
/// is exact at both ends: nothing counts before a byte is out, everything
/// counts once the whole body is. A file of no bytes counts with the one
/// before it.
int imagesSentOf(List<int> lengths, int sent, int total) {
  if (lengths.isEmpty) {
    return 0;
  }
  if (total <= 0 || sent >= total) {
    return lengths.length;
  }
  if (sent <= 0) {
    return 0;
  }
  var bytes = lengths.fold<int>(0, (sum, length) => sum + length);
  // In integers: a file ending at `end` of the files' bytes is out once
  // `sent * bytes >= end * total`.
  var count = 0;
  var end = 0;
  for (var length in lengths) {
    end += length;
    if (BigInt.from(sent) * BigInt.from(bytes) <
        BigInt.from(end) * BigInt.from(total)) {
      break;
    }
    count++;
  }
  return count;
}

/// What part of an upload is running, see [UploadProgress].
enum UploadPhase {
  /// The contents are being hashed, so that the server can be asked which of
  /// them it already holds.
  preparing,

  /// The server is being asked exactly that.
  asking,

  /// The images are on their way; this is the only phase with a measurable
  /// progress, see [UploadProgress.determinate].
  transferring,

  /// The last body is handed over and the server's answer is outstanding, see
  /// [uploadWaitingMessage] and issue #59.
  waiting,
}

/// How far an upload has got, in the one unit the person understands
/// (issue #70).
///
/// The whole of what [VAlbumClient.uploadNew] reports: which phase is running,
/// how many images of how many have arrived, and the [fraction] the wheel
/// shows. The batches the transfer is cut into are transport and are never
/// named here, see [UploadBatching].
class UploadProgress {
  /// What is running, see [UploadPhase].
  final UploadPhase phase;

  /// The images the server has *confirmed* — whole batches that answered.
  ///
  /// During [UploadPhase.preparing] this is the image being hashed instead:
  /// that phase counts its way through the picked files and there is nothing
  /// on the server yet.
  ///
  /// This is the number a failure speaks of (issue #64): what is on the
  /// server, never what merely left the device, see [imagesSent].
  final int imagesDone;

  /// The images whose bytes have fully gone out (issue #194): the confirmed
  /// ones plus those of the batch in flight that are sent, see
  /// [imagesSentOf]. What the dialog counts while transferring, because a
  /// batch of 25 photos would otherwise show 0 the whole time it is on its
  /// way. Never less than [imagesDone], never more than [imagesTotal], and it
  /// never runs backwards; the same as [imagesDone] outside the transfer.
  final int imagesSent;

  /// How many images are being uploaded.
  ///
  /// The number picked until the server has said which of them are new; from
  /// then on the number that is actually transferred, so that the count the
  /// person reads is the count that will arrive.
  final int imagesTotal;

  /// The transfer progress the wheel shows, in `[0, 1]`.
  ///
  /// It may move within a batch — the bytes of that batch mapped onto its
  /// images, so that a single large batch still shows a moving wheel — but
  /// never past what [imagesDone] will be once the batch answers, and never
  /// 1.0 before the last answer has arrived: the dialog is closed by the code,
  /// not by the value, see issue #59.
  final double fraction;

  const UploadProgress({
    required this.phase,
    required this.imagesDone,
    required this.imagesTotal,
    this.fraction = 0,
    int? imagesSent,
  }) : imagesSent = imagesSent ?? imagesDone;

  /// What the dialog shows before the upload has reported anything.
  factory UploadProgress.start(int images) => UploadProgress(
        phase: UploadPhase.preparing,
        imagesDone: images > 0 ? 1 : 0,
        imagesTotal: images,
      );

  /// Whether the wheel can show a value, or has to spin.
  bool get determinate => phase == UploadPhase.transferring;

  /// [fraction] as whole percent, for the number inside the wheel.
  int get percent => (fraction * 100).round().clamp(0, 100);

  /// The one line the dialog shows, see [uploadImageCountMessage].
  String lineOf(AppLocalizations l10n) => switch (phase) {
        UploadPhase.preparing => l10n.uploadPreparing(imagesTotal, imagesDone),
        UploadPhase.asking => uploadAskingMessage(l10n),
        UploadPhase.transferring => uploadImageCountMessage(
            l10n,
            imagesSent,
            imagesTotal,
          ),
        UploadPhase.waiting => uploadWaitingMessage(l10n),
      };

  @override
  bool operator ==(Object other) =>
      other is UploadProgress &&
      other.phase == phase &&
      other.imagesDone == imagesDone &&
      other.imagesSent == imagesSent &&
      other.imagesTotal == imagesTotal &&
      other.fraction == fraction;

  @override
  int get hashCode =>
      Object.hash(phase, imagesDone, imagesSent, imagesTotal, fraction);

  @override
  String toString() => "UploadProgress(${phase.name}, "
      "$imagesDone/$imagesTotal, sent: $imagesSent, $fraction)";
}

/// The greatest [UploadProgress.fraction] reported while an answer is still
/// outstanding, see [UploadProgress.fraction].
const double uploadProgressCeiling = 0.99;

/// An address of a video that a platform player may fetch without the
/// device's bearer, see [VAlbumClient.signMediaUrl] and issue #185.
@immutable
class SignedMediaUrl {
  /// The address to hand to the player: the one that was signed, plus
  /// `media=<signature>`.
  final String url;

  /// When the signature stops working, `null` where the server did not say.
  final DateTime? expires;

  const SignedMediaUrl(this.url, {this.expires});

  /// Whether the signature has run out at [now].
  bool expiredAt(DateTime now) => expires != null && !now.isBefore(expires!);

  @override
  String toString() => "SignedMediaUrl(${maskUrl(url)}, $expires)";
}

/// Turns the address of a video into one the platform player may fetch
/// without the device's bearer, see [VAlbumClient.mediaSigner] (issue #185).
///
/// Injected into the players rather than the whole client, like
/// [RenditionState]'s probe: a test answers it without a transport.
typedef MediaSigner = Future<SignedMediaUrl> Function(String url);

/// What the server says about a video rendition, see
/// [VAlbumClient.renditionState] and issues #74/#75.
enum RenditionStatus {
  /// The rendition is there and can be played.
  ready,

  /// The server is making it; ask again after [RenditionState.retryAfter].
  pending,

  /// There will be no rendition: the transcode failed, or the caller may not
  /// have it. Either way the caller falls back to the original.
  unavailable,
}

/// The answer of a rendition probe, see [VAlbumClient.renditionState].
///
/// Three states and not more: what the player has to decide is *play it*,
/// *wait* or *fall back to the original*. Why there will be no rendition —
/// a failed transcode (`RENDITION_FAILED`), a refusal, a server that cannot be
/// reached — makes no difference to that decision, and the server's own
/// sentence is kept in [message] for the log and for the speaking error of
/// issue #73.
class RenditionState {
  /// What the server said, see [RenditionStatus].
  final RenditionStatus status;

  /// How long to wait before asking again, only for [RenditionStatus.pending].
  ///
  /// The server's `Retry-After`, clamped to [renditionRetryFloor] ..
  /// [renditionRetryCap]: a missing, unreadable or absurd header must not turn
  /// into a retry storm, nor into a wait nobody sits through.
  final Duration retryAfter;

  /// The server's own words where it spoke, `null` otherwise.
  final String? message;

  /// Everything the server's answer said about itself, `null` where the state
  /// was not learned from a request (issue #184).
  final SourceAnswer? answer;

  const RenditionState(
    this.status, {
    this.retryAfter = renditionRetryDefault,
    this.message,
    this.answer,
  });

  /// Whether the rendition can be played right now.
  bool get isReady => status == RenditionStatus.ready;

  /// Whether the server is still making it.
  bool get isPending => status == RenditionStatus.pending;

  @override
  String toString() => "RenditionState(${status.name}, $retryAfter, $message)";
}

/// What the server answered to one ranged request, see
/// [VAlbumClient.probeSource] and issue #184.
///
/// The facts a failure entry of the [DiagnosticsLog] needs about a source:
/// the status or why there was none, the type and the length of the answer,
/// the size of the whole file, and the sentence of an `ErrorInfo`.
@immutable
class SourceAnswer {
  /// The status, `null` where the server could not be reached.
  final int? status;

  /// The reason phrase of the status, where the transport keeps one.
  final String? reason;

  /// The `Content-Type` of the answer.
  final String? contentType;

  /// The `Content-Length` of the answer — one byte for a ranged answer.
  final int? contentLength;

  /// The size of the whole file, out of `Content-Range` (or the length of a
  /// `200`), `null` where the answer does not say.
  final int? totalLength;

  /// The sentence of the server's `ErrorInfo`, `null` where it gave none.
  final String? message;

  /// Why nothing was answered, `null` where the server answered.
  final String? transportError;

  /// The server's `Retry-After`, clamped, see [RenditionState.retryAfter].
  final Duration retryAfter;

  const SourceAnswer({
    this.status,
    this.reason,
    this.contentType,
    this.contentLength,
    this.totalLength,
    this.message,
    this.transportError,
    this.retryAfter = renditionRetryDefault,
  });

  /// Whether the server delivers the file: `200`, or `206` for the range.
  bool get delivers => status == 200 || status == 206;

  /// The whole size a `Content-Range: bytes 0-0/<size>` names.
  static int? totalOf(String? contentRange) {
    if (contentRange == null) {
      return null;
    }
    var slash = contentRange.lastIndexOf("/");
    return slash < 0 ? null : int.tryParse(contentRange.substring(slash + 1));
  }

  /// The lines a failure entry says about this answer, see [DiagnosticsLog].
  List<String> get facts {
    var status = this.status;
    if (status == null) {
      return ["Server answered: nothing — ${transportError ?? "no answer"}"];
    }
    return [
      answerFact(
        status,
        reason: reason,
        contentType: contentType,
        contentLength: contentLength,
        totalLength: totalLength,
      ),
      if (message != null && message!.isNotEmpty) "Server said: $message",
    ];
  }

  @override
  String toString() => facts.join("; ");
}

/// What a rendition probe waits when the server names no `Retry-After`.
const Duration renditionRetryDefault = Duration(seconds: 10);

/// The shortest wait between two probes, whatever the server asks for.
const Duration renditionRetryFloor = Duration(seconds: 1);

/// The longest wait between two probes: somebody is looking at a poster and
/// waiting, and a minute is as long as that may take before the next word.
const Duration renditionRetryCap = Duration(seconds: 60);

/// Handle allowing to cancel a running upload.
class UploadHandle {
  bool _cancelled = false;

  /// Requests the running upload to stop.
  void cancel() => _cancelled = true;

  /// Whether [cancel] was called.
  bool get cancelled => _cancelled;
}

/// The single point of contact with the album server.
///
/// All URL construction and all HTTP traffic of the app goes through this
/// class, so that tests can inject a fake [http.Client].
class VAlbumClient {
  /// The URL of the JSON API, without trailing slash,
  /// e.g. `http://localhost:9090/valbum/data`.
  final String dataUrl;

  /// The token this device is paired with the server as, `null` while the app
  /// talks to the server anonymously.
  ///
  /// When set, every request of this client — reads, writes and the streamed
  /// upload alike — carries it as `Authorization: Bearer <token>`, see
  /// [authHeaders]. A server started with `--auth writes` (the default)
  /// refuses an anonymous write, see [pair].
  final String? token;

  /// The contact credential of a personal share link's session, `null`
  /// everywhere else (issue #202).
  ///
  /// Sent beside the link's token as [contactHeader] on every request of this
  /// client — never as a bearer and never in an address, so that neither a
  /// log line nor a URL ever carries it — see [authHeaders] and
  /// `contact_session.dart`.
  final String? contact;

  /// The header a [contact] credential travels in (`AuthService.CONTACT_HEADER`
  /// on the server).
  static const String contactHeader = "X-VAlbum-Contact";

  /// What the overview of everything shared with a contact (issue #267)
  /// asks for, `null` everywhere else: [sharedAll] for the overview itself,
  /// the id of one of its links for that link's view.
  ///
  /// Sent as [sharedHeader] beside the [contact] credential and instead of a
  /// bearer: the overview opens a link through the credential alone, the
  /// link's own token being nobody's to hand out.
  final String? shared;

  /// The header [shared] travels in (`AuthService.SHARED_HEADER`).
  static const String sharedHeader = "X-VAlbum-Shared";

  /// The value of [shared] naming the overview itself (`AuthService.SHARED_ALL`).
  static const String sharedAll = "all";

  /// The name of the user this device is signed in as, empty for "the library
  /// owner" (who has no name of their own) and while nobody is signed in.
  ///
  /// It is not sent anywhere — the [token] identifies the caller — but it
  /// names the cached copies of this device, see [cacheUser], and it is who
  /// the share dialog leaves out of the list of people to share with.
  final String userName;

  /// What this app has already seen, `null` if nothing is cached.
  ///
  /// Every answer of the server is written through into it, and only a
  /// *transport* failure — the server cannot be reached at all — is answered
  /// from it, see [loadResource] and issue #31.
  final OfflineCache? cache;

  /// Told whenever a load fell back to the [cache], or reached the server
  /// again; the views show what it says.
  ///
  /// *Reached* is decided in one place for every request this client makes,
  /// see [_ObservedTransport]: an answer — any answer, a `401` included — is
  /// the server speaking, and only a transport failure is being offline.
  final OfflineState? offlineState;

  /// Where every request of this client is written down, `null` in a test
  /// that does not care (issue #58).
  final DiagnosticsLog? log;

  /// How long a request may take before the server counts as unreachable.
  ///
  /// Without it a phone with a captive portal or a half-open connection waits
  /// forever instead of showing what it has.
  final Duration timeout;

  /// The transport as it was handed in: the one the app shares between its
  /// clients, undecorated, see [httpClient].
  final http.Client _transport;

  /// The transport every request actually goes through, see
  /// [_ObservedTransport].
  late final http.Client _http = _ObservedTransport(
    _transport,
    offlineState: offlineState,
    log: log,
  );

  /// The images whose original the platform could not decode, by image
  /// address (issue #313): the viewer shows each by the server's display
  /// rendition for as long as this client lives, so that paging back to one
  /// does not fetch and fail the original a second time, see `viewerPicture`.
  ///
  /// A HEIC named `.jpg` is the case it was made for: the server reads a
  /// picture by its bytes and renders it, the app picks a codec by the name.
  final Set<String> undecodableOriginals = {};

  VAlbumClient({
    required this.dataUrl,
    this.token,
    this.contact,
    this.shared,
    this.userName = "",
    http.Client? httpClient,
    this.cache,
    this.offlineState,
    this.log,
    this.timeout = const Duration(seconds: 15),
  }) : _transport = httpClient ?? http.Client();

  /// The transport this client sends its requests over.
  ///
  /// The *undecorated* one: a client for another server is built over the same
  /// transport and puts its own observer around it, see [withDataUrl].
  http.Client get httpClient => _transport;

  /// A client talking to [dataUrl] over the transport of this one.
  ///
  /// Used when the user points the app at a different server, see
  /// `ServerSettings`: only the URL changes, the transport (a fake one, in a
  /// test) stays the same.
  VAlbumClient withDataUrl(String dataUrl) => VAlbumClient(
        dataUrl: dataUrl,
        token: token,
        contact: contact,
        shared: shared,
        userName: userName,
        httpClient: _transport,
        cache: cache,
        offlineState: offlineState,
        log: log,
        timeout: timeout,
      );

  /// The same client, identifying itself with the given token from now on.
  ///
  /// `null` drops the token: the client talks to the server anonymously again.
  VAlbumClient withToken(String? token, {String? userName}) => VAlbumClient(
        dataUrl: dataUrl,
        token: token,
        contact: contact,
        shared: shared,
        userName: userName ?? this.userName,
        httpClient: _transport,
        cache: cache,
        offlineState: offlineState,
        log: log,
        timeout: timeout,
      );

  /// The same client, recognised as the given contact from now on, see
  /// [contact]; `null` forgets who the session is (issue #202).
  VAlbumClient withContact(String? contact) => VAlbumClient(
        dataUrl: dataUrl,
        token: token,
        contact: contact,
        shared: shared,
        userName: userName,
        httpClient: _transport,
        cache: cache,
        offlineState: offlineState,
        log: log,
        timeout: timeout,
      );

  /// The authorization headers of every request, empty while unpaired: the
  /// bearer, and beside it the [contact] credential of a personal link's
  /// session.
  Map<String, String> get authHeaders {
    var value = token;
    var person = contact;
    var overview = shared;
    if ((value == null || value.isEmpty) &&
        (person == null || person.isEmpty) &&
        (overview == null || overview.isEmpty)) {
      // The same constant as ever: an image provider keyed by its headers
      // finds what it cached under them.
      return const {};
    }
    return {
      if (value != null && value.isNotEmpty) "Authorization": "Bearer $value",
      if (person != null && person.isNotEmpty) contactHeader: person,
      if (overview != null && overview.isNotEmpty) sharedHeader: overview,
    };
  }

  /// Who the cached copies of this device belong to, see
  /// [OfflineCache.resourceKey] (issue #49).
  ///
  /// The empty string while nobody is signed in, `"@<name>"` otherwise —
  /// `"@"` for the library owner, whose name the server leaves empty. The
  /// token's presence is what tells the two apart: the server calls the
  /// unnamed owner and an anonymous caller both `""`, but they are shown
  /// different libraries, so their copies must not share a key.
  String get cacheUser {
    var value = token;
    return value == null || value.isEmpty ? "" : "@$userName";
  }

  /// Client talking to the server this app was loaded from (on the web), or to
  /// the [defaultDataUrl] on all other platforms.
  factory VAlbumClient.fromOrigin({
    String? token,
    String userName = "",
    http.Client? httpClient,
    OfflineCache? cache,
    OfflineState? offlineState,
    DiagnosticsLog? log,
  }) =>
      VAlbumClient(
        dataUrl: deriveDataUrl(Uri.base, isWeb: kIsWeb),
        token: token,
        userName: userName,
        httpClient: httpClient,
        cache: cache,
        offlineState: offlineState,
        log: log,
      );

  /// The URL of the resource at the given path (a list of folder names).
  String baseUrl(List<String> path) =>
      "$dataUrl${path.isEmpty ? "" : "/${path.join("/")}"}";

  /// The URL of the folder resource at [path], with a trailing slash.
  ///
  /// This is the URL an album is stored to, see [saveAlbum], and the URL its
  /// JSON representation is loaded from, see [jsonUrl].
  String folderUrl(List<String> path) {
    var pathString = path.join("/");
    return "$dataUrl/${pathString.isEmpty ? "" : "$pathString/"}";
  }

  /// The URL delivering the JSON representation of the resource at [path].
  String jsonUrl(List<String> path) => "${folderUrl(path)}?type=json";

  /// The URL delivering a thumbnail of the image at the given URL.
  ///
  /// An image address may carry the region of a crop (`?crop=…`, issue #212,
  /// see `croppedImageUrl`), which the thumbnail is then cut to.
  ///
  /// [large] asks for the server's large preview (`&size=large`, twice as
  /// high), which a starred 2×2 tile of a listing shows on a dense screen,
  /// see `wantsLargeThumbnail` and issue #241.
  String thumbnailUrl(String imageUrl, {bool large = false}) {
    var url =
        imageUrl.contains("?") ? "$imageUrl&type=tn" : "$imageUrl?type=tn";
    return large ? "$url&size=large" : url;
  }

  /// The URL delivering the original of the image at the given URL.
  String originalUrl(String imageUrl) => imageUrl;

  /// The URL of the display rendition of the HEIC/HEIF, AVIF, JPEG XL or raw
  /// picture at [imageUrl] (issues #186, #191, #193): a full-size JPEG of it,
  /// upright, which every platform can decode, see [needsDisplayRendition].
  /// It asks the `download` right, as the original does.
  ///
  /// Also of any picture whose original the platform failed to decode (issue
  /// #313, [undecodableOriginals]).
  String displayUrl(String imageUrl) => "$imageUrl?type=display";

  /// The URL of the playback rendition of the video at [imageUrl] (issue #74).
  ///
  /// What the app plays instead of the original: a faststart 720p file, which
  /// starts without the two round trips a 4K original costs for its index and
  /// without saturating a home server's Wi-Fi. The original stays what it was,
  /// the download, see [originalUrl].
  String playbackUrl(String imageUrl) => "$imageUrl?type=video";

  /// The URL of the three-second silent teaser of the video at [imageUrl].
  String teaserUrl(String imageUrl) => "$imageUrl?type=teaser";

  /// The [MediaSigner] of this client where the platform player cannot send
  /// the bearer, `null` where nothing needs signing (issue #185).
  ///
  /// On the web `video_player` hands the address to an HTML `<video>`
  /// element, which fetches it itself and ignores the `httpHeaders` it is
  /// given: a space that shows nothing to anonymous callers refuses every
  /// such fetch. So there — and only where this client carries a token, a
  /// device's or a share link's, because an anonymous caller has nothing to
  /// sign for and fetches the plain address — every address a player is
  /// handed is signed first, see [signMediaUrl]. Everywhere else the player
  /// sends the header itself and nothing changes.
  ///
  /// [isWeb] is the platform decision, injected by a test the way
  /// [deriveDataUrl] takes it.
  MediaSigner? mediaSigner({bool isWeb = kIsWeb}) {
    var value = token;
    if (!isWeb || value == null || value.isEmpty) {
      return null;
    }
    return signMediaUrl;
  }

  /// Asks the server, with this client's bearer, for a signed address of the
  /// video file at [url] (issue #185).
  ///
  /// [url] is the address the player would be handed — [originalUrl],
  /// [playbackUrl] or [teaserUrl] — and says which file it is by its
  /// `?type=`. The server checks what the plain request would be checked for
  /// and answers a signature for exactly that path and kind, ten minutes
  /// long; the address handed back is [url] itself with `media=` appended, so
  /// a proxy that rewrites the path in front of the server changes nothing.
  /// The token never appears in it. Throws a [VAlbumException] with the
  /// server's reason where it refuses.
  Future<SignedMediaUrl> signMediaUrl(String url) async {
    var uri = Uri.parse(url);
    var type = uri.queryParameters["type"];
    var kind = switch (type) {
      null => "original",
      "video" => "video",
      "teaser" => "teaser",
      _ => throw ArgumentError.value(url, "url", "no video file"),
    };
    var asked = uri.replace(
        queryParameters: {"type": "media-url", "for": kind}).toString();
    var response = await _http
        .get(Uri.parse(asked), headers: authHeaders)
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoading("'${maskUrl(asked)}'"),
        url: asked,
      );
    }
    var answer = MediaUrl.read(JsonReader.fromString(response.body));
    var separator = url.contains("?") ? "&" : "?";
    return SignedMediaUrl(
      "$url${separator}media=${Uri.encodeQueryComponent(answer.media)}",
      expires: DateTime.tryParse(answer.expires),
    );
  }

  /// The URL of the crop of one face of the image at [imageUrl] (issue #124).
  ///
  /// [index] is the [FaceInfo.index] of the answer this client read — the
  /// position in the album's answer, stable for that answer alone. A face the
  /// server has no detection for (a stored tag, issue #125) has no crop at
  /// all: it is drawn from the picture and the box instead, see
  /// `persons_view.dart`.
  String faceUrl(String imageUrl, int index) =>
      "$imageUrl?type=face&face=$index";

  /// The bytes of the face crop at [imageUrl] / [index], see [faceUrl].
  ///
  /// The same transport the thumbnails take, and for the same two reasons:
  /// the request carries the device token — a face is answered to signed-in
  /// members alone (issue #124) — and what was fetched is kept in the
  /// [cache], so an editor opened once still shows its crops while the server
  /// is away.
  Future<Uint8List> faceBytes(String imageUrl, int index) async {
    var url = faceUrl(imageUrl, index);
    http.Response response;
    try {
      response = await _http
          .get(Uri.parse(url), headers: authHeaders)
          .timeout(timeout);
    } catch (error) {
      if (!isTransportFailure(error)) {
        rethrow;
      }
      var entry = await cache?.getThumbnail(url, user: cacheUser);
      if (entry == null) {
        rethrow;
      }
      return entry.bytes;
    }
    if (response.statusCode == notReadyStatus) {
      // Not made yet by the server's background (issue #256): no failure,
      // nothing to log, and nothing the offline store could stand in for.
      throw ImageNotReady(url,
          retryAfter: notReadyRetryAfterOf(response.headers["retry-after"]));
    }
    if (response.statusCode != 200) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoading("'$url'"),
      );
    }
    await cache?.putThumbnail(url, response.bodyBytes, user: cacheUser);
    return response.bodyBytes;
  }

  /// What the server answers for [url], learned with one request of this
  /// client's own (issue #184).
  ///
  /// A `GET` of the first byte (`Range: bytes=0-0`) with the bearer this
  /// client carries: a player fetches its URL itself and tells nobody what
  /// the server answered, so where a video will not play this is how the view
  /// learns it — the status, the `Content-Type`, the `Content-Length` and the
  /// whole size out of `Content-Range`, and the sentence of an `ErrorInfo`.
  ///
  /// Straight over the undecorated transport, so the [log] does not get a
  /// second entry for what the asking view writes down with all its facts;
  /// an answer still counts as the server being reached. Never throws: a
  /// server that cannot be reached is an answer of its own,
  /// [SourceAnswer.transportError].
  Future<SourceAnswer> probeSource(String url) async {
    http.Response response;
    try {
      response = await _transport.get(Uri.parse(url),
          headers: {...authHeaders, "Range": "bytes=0-0"}).timeout(timeout);
    } catch (error) {
      return SourceAnswer(
        transportError:
            isTransportFailure(error) ? transportMessage(error) : "$error",
      );
    }
    offlineState?.online();
    var status = response.statusCode;
    var headers = response.headers;
    return SourceAnswer(
      status: status,
      reason: response.reasonPhrase,
      contentType: headers["content-type"],
      contentLength: int.tryParse(headers["content-length"] ?? "") ??
          response.bodyBytes.length,
      totalLength: SourceAnswer.totalOf(headers["content-range"]) ??
          (status == 200
              ? int.tryParse(headers["content-length"] ?? "")
              : null),
      message: status >= 200 && status < 300 && status != 202
          ? null
          : errorMessage(response.body),
      retryAfter: retryAfterOf(headers["retry-after"]),
    );
  }

  /// Whether the rendition at [url] can be played, see [RenditionState].
  ///
  /// One lightweight request with the bearer this client carries, see
  /// [probeSource]: the server answers `206` — or `200` where it ignores the
  /// range — for a rendition that is there, `202` with a `Retry-After` while
  /// it is still being made, and `500` once the transcode has failed, see
  /// issue #74. A `HEAD` would be cheaper still, but one byte also proves that
  /// the range requests the player depends on are really answered.
  ///
  /// Never throws: a server that cannot be reached is not a reason to refuse
  /// the video, it is a reason to fall back to the original, which is what
  /// [RenditionStatus.unavailable] says.
  Future<RenditionState> renditionState(String url) async {
    var answer = await probeSource(url);
    if (answer.transportError != null) {
      return RenditionState(
        RenditionStatus.unavailable,
        message: answer.transportError,
        answer: answer,
      );
    }
    if (answer.delivers) {
      return RenditionState(RenditionStatus.ready, answer: answer);
    }
    if (answer.status == 202) {
      return RenditionState(
        RenditionStatus.pending,
        retryAfter: answer.retryAfter,
        message: answer.message,
        answer: answer,
      );
    }
    return RenditionState(
      RenditionStatus.unavailable,
      message: answer.message,
      answer: answer,
    );
  }

  /// The `Retry-After` of a picture not made yet (issue #258), `null` where
  /// the server named none: what a page waits at most before it asks again,
  /// see [NotReadyReAsk].
  static Duration? notReadyRetryAfterOf(String? header) =>
      int.tryParse((header ?? "").trim()) == null ? null : retryAfterOf(header);

  /// The `Retry-After` header as a duration, clamped, see
  /// [RenditionState.retryAfter].
  ///
  /// Only the delta-seconds form is read. The HTTP-date form is legal but
  /// depends on the two clocks agreeing, and the app has no business guessing
  /// at that: it waits the default instead.
  static Duration retryAfterOf(String? header) {
    var seconds = int.tryParse((header ?? "").trim());
    if (seconds == null) {
      return renditionRetryDefault;
    }
    if (seconds < renditionRetryFloor.inSeconds) {
      return renditionRetryFloor;
    }
    if (seconds > renditionRetryCap.inSeconds) {
      return renditionRetryCap;
    }
    return Duration(seconds: seconds);
  }

  /// Loads the resource at the given path.
  ///
  /// Network first, cache second: the server is asked, its answer is written
  /// through into the [cache], and only if the server cannot be *reached* does
  /// what the cache holds answer instead — the app is then told it is offline,
  /// see [OfflineState]. A server that answers with a status is the server
  /// speaking: that refusal is reported, never masked by an older copy — and
  /// it clears the offline state, because the server *answered*; that happens
  /// for every request alike, see [_ObservedTransport] and issue #57.
  Future<Resource?> loadResource(List<String> path) async {
    var uri = jsonUrl(path);
    if (kDebugMode) {
      print("fetching $uri");
    }
    http.Response response;
    try {
      response = await _http
          .get(Uri.parse(uri), headers: authHeaders)
          .timeout(timeout);
    } catch (error) {
      if (!isTransportFailure(error)) {
        rethrow;
      }
      return _cachedResource(path, uri, error);
    }
    if (response.statusCode != 200) {
      // An answer, whatever its status: the server is there, so nothing
      // cached stands in for it — a 404 is "not found", never "offline".
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoading("'$uri'"),
        url: uri,
      );
    }
    // Parsed before it is cached: an answer that is not album data must not
    // become the cached copy of this album.
    var resource = parseResource(response.body, uri);
    await cache?.putResource(dataUrl, path, response.body, user: cacheUser);
    return resource;
  }

  /// The URL delivering the JSON representation of [path] as a caller of the
  /// given clearance would receive it, see [loadPreview].
  ///
  /// `viewAs` can only *lower* the caller's own clearance, so it is safe for
  /// anyone to send; the server decides what it answers with.
  String previewUrl(List<String> path, String viewAs) =>
      "${jsonUrl(path)}&viewAs=$viewAs";

  /// Loads the resource at [path] as a caller of the clearance [viewAs]
  /// (`"members"` or `"public"`) would receive it, see issue #46.
  ///
  /// This is the album author's preview of what the family or a share link
  /// sees, and it deliberately does **not** touch the [cache]: the answer is a
  /// *smaller* album than the one this device is entitled to, and writing it
  /// through would make the next offline view of the album show the preview
  /// instead of the album. For the same reason nothing is served from the
  /// cache here — a preview that cannot be fetched is no preview, and the
  /// reason is reported instead.
  ///
  /// A server refusing the request (an unknown value, a caller it does not
  /// know) answers with its own reason, which is thrown as a
  /// [VAlbumException] like any other refusal.
  Future<Resource?> loadPreview(List<String> path, String viewAs) async {
    var uri = previewUrl(path, viewAs);
    if (kDebugMode) {
      print("fetching preview $uri");
    }
    http.Response response;
    try {
      response = await _http
          .get(Uri.parse(uri), headers: authHeaders)
          .timeout(timeout);
    } catch (error) {
      if (!isTransportFailure(error)) {
        rethrow;
      }
      throw VAlbumException(
        platformMessages.serverUnreachableNoPreview(transportMessage(error)),
      );
    }
    if (response.statusCode != 200) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoading("'$uri'"),
      );
    }
    return parseResource(response.body, uri);
  }

  /// The resource in an answer of the server, never a raw parse failure.
  ///
  /// A status of 200 does not mean an album server answered: pointed at the
  /// wrong URL the app is served the web server's `index.html` (the album
  /// server answers every unknown extension-less path with it, so that deep
  /// links work), and the user then saw a `FormatException` quoting HTML. What
  /// this says instead names the address that answered and the remedy, see
  /// issue #35.
  static Resource parseResource(String body, String url) {
    Resource? resource;
    try {
      resource = Resource.read(JsonReader.fromString(body));
    } catch (_) {
      // Not album data at all; the message below says so.
    }
    if (resource == null) {
      throw notAlbumData(url);
    }
    return resource;
  }

  /// The failure of an answer that is not album data, see [parseResource].
  static VAlbumException notAlbumData(String url) =>
      VAlbumException(platformMessages.notVAlbumServer("'$url'"));

  /// The last copy of [path] this app saw, after the server could not be
  /// reached.
  ///
  /// Throws a [VAlbumException] saying so when there is none: an empty screen
  /// would leave the user guessing whether the album is gone or the server is.
  Future<Resource?> _cachedResource(
    List<String> path,
    String uri,
    Object error,
  ) async {
    var entry = await cache?.getResource(dataUrl, path, user: cacheUser);
    if (entry == null) {
      offlineState?.goneOffline(null);
      throw VAlbumException(
        platformMessages.serverUnreachableNoCache(transportMessage(error)),
      );
    }
    offlineState?.goneOffline(entry.storedAt);
    if (kDebugMode) {
      print("offline, copy from ${entry.storedAt} of $uri");
    }
    return Resource.read(JsonReader.fromString(entry.text));
  }

  /// The bytes of the thumbnail at the given image URL.
  ///
  /// Thumbnails go through this client rather than through `Image.network`,
  /// for two reasons: the request carries the device token (a server started
  /// with `--auth all` refuses an anonymous image), and what was fetched is
  /// kept in the [cache], so an album already visited still shows its tiles
  /// while the server is away.
  ///
  /// [large] asks for the large preview, see [thumbnailUrl].
  Future<Uint8List> thumbnailBytes(String imageUrl,
      {bool large = false}) async {
    var url = thumbnailUrl(imageUrl, large: large);
    http.Response response;
    try {
      response = await _http
          .get(Uri.parse(url), headers: authHeaders)
          .timeout(timeout);
    } catch (error) {
      if (!isTransportFailure(error)) {
        rethrow;
      }
      var entry = await cache?.getThumbnail(url, user: cacheUser);
      if (entry == null) {
        rethrow;
      }
      return entry.bytes;
    }
    if (response.statusCode == notReadyStatus) {
      // Not made yet by the server's background (issue #256): no failure,
      // nothing to log, and nothing the offline store could stand in for.
      throw ImageNotReady(url,
          retryAfter: notReadyRetryAfterOf(response.headers["retry-after"]));
    }
    if (response.statusCode != 200) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoading("'$url'"),
      );
    }
    await cache?.putThumbnail(url, response.bodyBytes, user: cacheUser);
    return response.bodyBytes;
  }

  /// The `Accept` header of [pictureBytes].
  static const String pictureAccept = "image/*";

  /// The bytes of the original or the display rendition at [url], as the
  /// viewer shows it (issue #343, `viewer_picture.dart`).
  ///
  /// Through this client, with its identity, as a thumbnail is fetched — and
  /// as the engine's `NetworkImage` fetched it before, which the viewer no
  /// longer uses, so that the bytes can be kept and decoded twice from one
  /// download. Over the undecorated transport like [probeSource]: a failed
  /// picture is written into the [log] by the viewer, once, with all its
  /// facts, as it always was. Without the [timeout], as `NetworkImage` was: an
  /// original of 25 MB on a slow line takes longer than that, and a picture on
  /// its way leaves the thumbnail on the screen, not an error.
  ///
  /// What it throws tells the viewer's cases apart as `NetworkImage` did:
  /// [ImageNotReady] for a picture the server has not made yet (`202`, issue
  /// #256), a [NetworkImageLoadException] for any other answer than `200`, the
  /// transport's own error where the server could not be reached. Never
  /// answered from the offline cache: originals are not kept there.
  Future<Uint8List> pictureBytes(String url) async {
    var uri = Uri.parse(url);
    var request = http.Request("GET", uri)
      ..headers.addAll(authHeaders)
      // Says what is wanted: a picture to show, not a file to save — the
      // one thing that tells this fetch from a download of the same file.
      ..headers["Accept"] = pictureAccept;
    var response = await _transport.send(request);
    offlineState?.online();
    var status = response.statusCode;
    if (status != 200) {
      // What the server said is the viewer's to ask, see [probeSource].
      unawaited(response.stream.drain<void>().catchError((_) {}));
      if (status == notReadyStatus) {
        throw ImageNotReady(url,
            retryAfter: notReadyRetryAfterOf(response.headers["retry-after"]));
      }
      throw NetworkImageLoadException(statusCode: status, uri: uri);
    }
    return response.stream.toBytes();
  }

  /// Whether the given error means the server could not be reached at all.
  ///
  /// This is the whole of "offline": a refusal, a missing album or a server
  /// error are answers, and answers are shown as they are.
  /// What a transport failure says, without the exception's own decoration.
  static String transportMessage(Object error) => switch (error) {
        http.ClientException(message: var message) => message,
        TimeoutException() => platformMessages.noAnswerInTime,
        _ => error.toString(),
      };

  static bool isTransportFailure(Object error) =>
      error is http.ClientException ||
      error is TimeoutException ||
      isSocketError(error);

  /// Stores the given resource at the given URL.
  Future<void> putResource(String url, Resource resource) async {
    var response = await _http.put(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: resource.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingStoring("'$url'"),
      );
    }
  }

  /// Stores the given album as the `index.json` sidecar of its own folder.
  ///
  /// The album is written to its own URL (the folder at [path]); the server
  /// keeps the previous sidecar as a backup. Throws a [VAlbumException] naming
  /// the HTTP status if the server refuses the write.
  ///
  /// The answer says where the album is *now*: writing its properties writes
  /// its folder name, so a changed title or date renames the folder and the
  /// [CreateResult.path] is the new one, with [CreateResult.message] saying so
  /// (see issue #130). Nothing moved where the message is empty.
  Future<CreateResult> saveAlbum(List<String> path, AlbumInfo album) =>
      _saveFolder(path, album);

  /// Stores the given listing as the `index.json` sidecar of its own folder.
  ///
  /// The counterpart of [saveAlbum] for a folder of folders: its title and its
  /// placement rule, see issue #48. The derived [FolderInfo.effectiveDate] of
  /// the children travels along with what was loaded; the server drops it
  /// before it writes, so nothing derived is ever frozen into a sidecar. A
  /// changed title renames the folder, exactly as it renames an album's, and
  /// the answer says where it is now (issue #130).
  Future<CreateResult> saveListing(List<String> path, ListingInfo listing) =>
      _saveFolder(path, listing);

  /// Writes the sidecar of the folder at [path] and answers where it is now.
  ///
  /// A server from before issue #130 answers an empty body; it renamed
  /// nothing, so the folder is where it was asked for — which is exactly what
  /// [createAlbum] does with an older server's answer.
  Future<CreateResult> _saveFolder(List<String> path, Resource resource) async {
    var asked = path.join("/");
    var response = await _http.put(
      Uri.parse(folderUrl(path)),
      encoding: Encoding.getByName("utf-8"),
      body: resource.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingStoring("'$asked'"),
      );
    }
    return _createResult(response.body, asked);
  }

  /// The [CreateResult] in [body], or one naming [asked] where there is none.
  CreateResult _createResult(String body, String asked) {
    if (body.trim().isEmpty) {
      return CreateResult(path: asked);
    }
    CreateResult result;
    try {
      result = CreateResult.read(JsonReader.fromString(body));
    } catch (_) {
      // Not a CreateResult: an older server answering something else.
      return CreateResult(path: asked);
    }
    return result.path.isEmpty ? CreateResult(path: asked) : result;
  }

  /// Creates the album [album] as a new folder named [AlbumInfo.path] below
  /// the folder at [folderPath].
  ///
  /// The folder that is asked for is not necessarily the folder the album ends
  /// up in: a placement rule on the folder above files the album into its year
  /// (or month) folder, see issue #48. The answer therefore says where the
  /// album landed — the [CreateResult.path] is relative to the root of the
  /// caller's space, and [CreateResult.message] says why it is not where it
  /// was asked for.
  ///
  /// A server that answers with an empty body (or with something that is no
  /// [CreateResult]) is one from before issue #48: it created the album
  /// exactly where it was asked to, so that is what is answered.
  ///
  /// With [fileByDate] (`?file=date`, issue #330) the album is filed by its
  /// own date: the server looks from [folderPath] upwards for the nearest
  /// folder with a placement rule and files the album there. The folder
  /// picker asks for it, which opens wherever the album nearest in time lies;
  /// an older server ignores the parameter and creates where it was asked.
  Future<CreateResult> createAlbum(
    List<String> folderPath,
    AlbumInfo album, {
    bool fileByDate = false,
  }) async {
    var path = [...folderPath, album.path];
    var asked = path.join("/");
    var url = folderUrl(path) + (fileByDate ? "?file=date" : "");

    var response = await _http.put(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: album.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingCreating("'$asked'"),
      );
    }

    return _createResult(response.body, asked);
  }

  /// Uploads the given files to the resource at the given URL.
  ///
  /// Reports the progress of the *transfer* in percent to [onProgress]: the
  /// body is handed to the transport as a stream the transport itself pulls,
  /// and a byte is counted when it is pulled, not when it was read from the
  /// phone's storage, see [_CountingRequest] and issue #59. On a link slower
  /// than the disk the two are worlds apart, and the number the user was shown
  /// used to be the faster of them.
  ///
  /// [onTransferred] is told the same in bytes — sent so far and the body's
  /// total — which is what [uploadNew] maps onto the files, see
  /// [imagesSentOf] and issue #194.
  ///
  /// The upload stops as soon as [handle] is cancelled: the body stream fails,
  /// the request fails with it, and this throws — a cancelled upload never
  /// answers an [UploadResult], whatever the transport made of the truncated
  /// body.
  ///
  /// Answers what the server did with every file: contents the album already
  /// holds are reported as [uploadPresent] and are not stored a second time,
  /// see [uploadNew]. A server that answers with an empty body (before issue
  /// #29) is taken to have stored everything it was sent.
  ///
  /// Throws a [VAlbumException] naming the server's reason if the server
  /// refuses the upload — an unpaired device, for instance.
  Future<UploadResult> uploadFiles(
    String url,
    List<UploadFile> files, {
    void Function(int percent)? onProgress,
    void Function(int sent, int total)? onTransferred,
    UploadHandle? handle,
  }) async {
    var uri = Uri.parse(url);
    void transferred(int sent, int total) {
      onTransferred?.call(sent, total);
      onProgress?.call(_percent(sent, total));
    }

    int status;
    String body;
    try {
      (
        status: status,
        body: body,
      ) = files.isNotEmpty && files.every((file) => file.blob != null)
          ? await _sendBlobs(uri, files, transferred, handle)
          : await _sendStreamed(uri, files, transferred, handle);
    } catch (error) {
      // A cancelled upload fails the body stream (or aborts the browser's
      // request); whatever the transport made of that is not worth quoting,
      // the user knows what they did.
      if (handle != null && handle.cancelled) {
        throw VAlbumException(uploadCancelledMessage(platformMessages));
      }
      rethrow;
    }
    return uploadAnswer(status, body, url, files, handle: handle);
  }

  /// What an upload to [url] comes to, once the server answered [status]
  /// with [body] — the one reading of the answer, whichever transport carried
  /// the request (issue #170).
  ///
  /// A cancelled upload is refused even with an answer in hand: a transport
  /// that buffers the whole body (a test double, a proxy) can answer a request
  /// that was cancelled halfway, and a cancelled upload must never be reported
  /// as a success. A refusal names the server's reason, see [failure]; any
  /// other answer is read by [uploadResult].
  static UploadResult uploadAnswer(
    int status,
    String body,
    String url,
    List<UploadFile> files, {
    UploadHandle? handle,
  }) {
    if (handle != null && handle.cancelled) {
      throw VAlbumException(uploadCancelledMessage(platformMessages));
    }
    if (status == 415 && errorMessage(body) == null) {
      // A server built before issue #186 refuses a whole batch for one file
      // it does not take, and says nothing about which: the files are named
      // here, by what that server took (its extensions), so the person is not
      // left with a bare status.
      var suspects = [
        for (var file in files)
          if (!olderServerExtensions.contains(extensionOf(file.name)))
            file.name,
      ];
      var names =
          (suspects.isEmpty ? [for (var file in files) file.name] : suspects)
              .join(", ");
      throw VAlbumException(
        platformMessages.uploadFormatRefused(names),
        status: status,
        url: url,
      );
    }
    if (status >= 300) {
      throw failure(status, body, platformMessages.doingUploading("'$url'"));
    }
    return uploadResult(body, files);
  }

  /// The upload as every platform but the web sends it: a streamed
  /// `MultipartRequest` whose body is counted as the transport pulls it, see
  /// [_CountingRequest].
  Future<({int status, String body})> _sendStreamed(
    Uri uri,
    List<UploadFile> files,
    void Function(int sent, int total) onTransferred,
    UploadHandle? handle,
  ) async {
    var multipart = http.MultipartRequest("PUT", uri);
    for (var file in files) {
      multipart.files.add(
        http.MultipartFile(
          file.name,
          file.openRead(),
          file.length,
          filename: file.name,
        ),
      );
    }
    var contentLength = multipart.contentLength;

    // Finalized *before* the headers are copied: `MultipartRequest` writes its
    // `content-type` (with the boundary of the body it is about to produce)
    // only in `finalize()`. Copying the headers first sent a multipart body
    // without a content type, which the server refused with 415, see issue
    // #35.
    var multipartBody = multipart.finalize();

    var request = _CountingRequest(
      "PUT",
      uri,
      multipartBody,
      handle: handle,
      onTransferred: (transferred) => onTransferred(transferred, contentLength),
    );
    request.headers.addAll(multipart.headers);
    request.headers.addAll(authHeaders);
    request.contentLength = contentLength;

    var response = await _http.send(request);
    var body = await response.stream.bytesToString();
    return (status: response.statusCode, body: body);
  }

  /// The upload of a browser (issue #170): the picked `Blob`s as a `FormData`
  /// over `XMLHttpRequest`, the bytes never copied into Dart, see
  /// `browser_upload.dart`.
  ///
  /// The request does not pass the [http.Client], so what [_ObservedTransport]
  /// does for every other request is done here: a failure is written into
  /// the [log], and an answer — any answer — means the server was reached.
  Future<({int status, String body})> _sendBlobs(
    Uri uri,
    List<UploadFile> files,
    void Function(int sent, int total) onTransferred,
    UploadHandle? handle,
  ) async {
    var headers = authHeaders;
    var bearer = headers.containsKey("Authorization");
    ({int status, String body}) answer;
    try {
      answer = await sendBlobForm(
        uri,
        [for (var file in files) (name: file.name, blob: file.blob!)],
        headers: headers,
        onProgress: onTransferred,
        cancelled: handle == null ? null : () => handle.cancelled,
      );
    } catch (error) {
      log?.failed("PUT", uri.toString(), error: error, bearer: bearer);
      rethrow;
    }
    offlineState?.online();
    if (answer.status >= 400) {
      log?.refused(
        "PUT",
        uri.toString(),
        status: answer.status,
        contentLength: answer.body.length,
        message: errorMessage(answer.body),
        bearer: bearer,
      );
    }
    return answer;
  }

  /// [transferred] of [total] bytes, in percent; an empty body is all sent.
  static int _percent(int transferred, int total) =>
      total <= 0 ? 100 : (100 * transferred / total).round();

  /// The hash of [file]'s contents: through Web Crypto where the file is a
  /// browser `Blob`, by reading [UploadFile.openRead] everywhere else.
  ///
  /// A `Blob` is followed by a return to the event loop, so that hashing a
  /// hundred photos in a browser is a hundred tasks, never one (issue #170).
  static Future<String> _hashOf(UploadFile file) async {
    var blob = file.blob;
    if (blob == null) {
      return sha256Of(file.openRead());
    }
    var hash = await sha256OfBlob(blob);
    await Future<void>.delayed(Duration.zero);
    return hash;
  }

  /// The server's answer to an upload of the given files.
  ///
  /// A server that says nothing stored what it was sent: that is what the
  /// upload meant before the answer existed, so an older server keeps working.
  static UploadResult uploadResult(String body, List<UploadFile> files) {
    if (body.trim().isNotEmpty) {
      try {
        return UploadResult.read(JsonReader.fromString(body));
      } catch (_) {
        // Not an answer this app understands; fall back to the assumption
        // below rather than failing an upload that has already happened.
      }
    }
    return UploadResult(
      files: [
        for (var file in files)
          UploadedFile(
            name: file.name,
            storedAs: file.name,
            hash: file.sha256 ?? "",
            status: uploadStored,
          ),
      ],
    );
  }

  /// Asks the album at [path] which of the given contents it already holds.
  ///
  /// Asking is a read: it works without a paired device wherever reading does.
  Future<UploadCheckResult> checkUploads(
    List<String> path,
    List<String> hashes,
  ) async {
    var url = "${folderUrl(path)}?action=check";
    var check = UploadCheck(
      hashes: [for (var hash in hashes) ContentHash(hash: hash)],
    );
    var body = StringBuffer();
    check.writeContent(jsonStringWriter(body));

    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return UploadCheckResult.read(JsonReader.fromString(response.body));
  }

  /// Moves the named entries of the folder at [path] into [target].
  ///
  /// [target] is a folder path relative to the root of the caller's space,
  /// the empty string being the root itself; [names] are entries of the
  /// folder at [path] — image files, or the names of sub-folders (albums and
  /// folders of folders). Naming the representative of a group moves the
  /// whole group, see issue #47.
  ///
  /// The answer carries one [MoveOutcome] per name: the name the entry has at
  /// the target now, or the reason it stayed where it was. A refusal of the
  /// whole request — an unpaired device, a target outside the space — is the
  /// server speaking and is thrown as a [VAlbumException] carrying its
  /// message, like every other refused write.
  ///
  /// [created] says the target was created for this move, in the dialog it
  /// was asked from — the server cannot tell, and only such an album is given
  /// a cover by what arrives, see issue #277. [cover] names the one of
  /// [names] the move was opened on (issue #273), sent only with [created].
  Future<MoveResult> move(
    List<String> path,
    String target,
    List<String> names, {
    bool created = false,
    String? cover,
  }) async {
    var url = "${folderUrl(path)}?action=move";
    var request = MoveRequest(
      target: target,
      names: [for (var name in names) MoveName(name: name)],
      created: created ? CreatedTarget(cover: cover ?? "") : null,
    );
    var body = StringBuffer();
    request.writeContent(jsonStringWriter(body));

    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingMoving("'$target'"),
      );
    }
    return MoveResult.read(JsonReader.fromString(response.body));
  }

  /// Adds the named photographs of the folder at [path] to the collection at
  /// [target], see issue #221.
  ///
  /// [path] is an album or a collection; [target] is the path of a collection
  /// relative to the root of the caller's space. Nothing is copied: the
  /// collection stores a reference to each photograph. The answer carries one
  /// [MoveOutcome] per name: the name the photograph has in the collection,
  /// and a sentence where it was already there or was refused. A refusal of
  /// the whole request is thrown as a [VAlbumException] carrying the server's
  /// message, like every other refused write.
  ///
  /// [created] says the collection was created for these photographs, in the
  /// dialog they were sent from: only such a collection is given a cover by
  /// what arrives, see issue #277.
  Future<MoveResult> collect(
    List<String> path,
    String target,
    List<String> names, {
    bool created = false,
  }) async {
    var url = "${folderUrl(path)}?action=collect";
    var request = MoveRequest(
      target: target,
      names: [for (var name in names) MoveName(name: name)],
      created: created ? CreatedTarget() : null,
    );
    var body = StringBuffer();
    request.writeContent(jsonStringWriter(body));

    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAddingReferences("'$target'"),
      );
    }
    return MoveResult.read(JsonReader.fromString(response.body));
  }

  /// Keeps the [copies] of the photograph [original] as references to it, see
  /// issue #307: every copy is replaced in its album by a reference to the
  /// original, in the copy's place, and the copy's file goes into the trash of
  /// that album. All paths are those of a [DuplicateCopy], `album/name`
  /// relative to the space root.
  ///
  /// The answer carries one [MoveOutcome] per copy, named as asked: the name
  /// of the reference that replaced it, or the server's reason why that copy
  /// stays. With [dryRun] nothing is done, and a copy that would be replaced
  /// answers an empty message. A refusal of the whole request is thrown as a
  /// [VAlbumException] carrying the server's message.
  Future<MoveResult> keepAsReferences(
    String original,
    List<String> copies, {
    bool dryRun = false,
  }) async {
    var action = dryRun ? "keep-as-references-check" : "keep-as-references";
    var url = "${folderUrl(const [])}?action=$action";
    var request = KeepAsReferencesRequest(
      original: original,
      copies: [for (var copy in copies) MoveName(name: copy)],
    );
    var body = StringBuffer();
    request.writeContent(jsonStringWriter(body));

    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingKeepingAsReferences("'$original'"),
      );
    }
    return MoveResult.read(JsonReader.fromString(response.body));
  }

  /// The photographs below the folder at [path] that match [query], see issue
  /// #227: the search view, never stored.
  ///
  /// The answer is an album of [AlbumKind.search] whose photographs are each
  /// as the caller is shown them in their own album, named by their path
  /// below the folder, so `<path>/<name>` addresses the photograph itself. At
  /// a saved search the server searches where the saved search looks. Members
  /// only: a share link and an anonymous caller are refused with the server's
  /// own sentence, as is a query this server cannot read.
  ///
  /// A query with a [SearchContent] (the AI search of issue #257) is answered
  /// by similarity, the nearest first, [count] photos at most (the server's
  /// page where `null`); one the server cannot answer now — content search
  /// switched off, the embedder down — is refused with its reason.
  Future<AlbumInfo> search(
    List<String> path,
    SearchQuery query, {
    int? count,
  }) async {
    var url =
        "${folderUrl(path)}?action=search${count == null ? "" : "&count=$count"}";
    var body = StringBuffer();
    query.writeContent(jsonStringWriter(body));
    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    var resource = Resource.read(JsonReader.fromString(response.body));
    if (resource is! AlbumInfo) {
      throw VAlbumException(platformMessages.doingAsking("'$url'"));
    }
    return resource;
  }

  /// What the search view offers to choose from below the folder at [path]:
  /// the persons, places, labels and cameras of the photographs the caller
  /// may see there, see issue #227.
  Future<SearchOptions> searchOptions(List<String> path) async {
    var url = "${folderUrl(path)}?type=search-options";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return SearchOptions.read(JsonReader.fromString(response.body));
  }

  /// The albums and folders below the folder at [path] whose title, folder
  /// name or date matches [text], the best first: the search field of the
  /// folder picker, see issue #261 (`?type=folders&q=<text>`).
  ///
  /// Only what the caller may see is answered, at most [limit] of it; the
  /// answer says whether there was more. A refusal is thrown with the
  /// server's own sentence.
  ///
  /// With [pictures] each match is the tile the listing it lies in shows
  /// the caller, its picture included (`&pictures=true`, issue #332: the
  /// albums a search finds); an older server answers them without.
  Future<FolderMatches> findFolders(
    List<String> path,
    String text, {
    int limit = 50,
    bool pictures = false,
  }) async {
    var url = "${folderUrl(path)}?type=folders"
        "&q=${Uri.encodeQueryComponent(text)}&limit=$limit"
        "${pictures ? "&pictures=true" : ""}";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return FolderMatches.read(JsonReader.fromString(response.body));
  }

  /// The album of the caller's space nearest to [day], the one a move of
  /// photographs taken that day suggests, see issue #279
  /// (`?type=folders&near=<millis>`): an album whose photographs span the day,
  /// else the one whose time lies nearest to it.
  ///
  /// Only an album the caller may see and may add to is answered, and never
  /// [source] — the album the photographs come from — while there is any
  /// other. No match where nothing is dated. A refusal is thrown with the
  /// server's own sentence.
  Future<FolderMatches> nearestAlbum(
    DateTime day, {
    List<String> source = const [],
  }) async {
    var from = source.isEmpty
        ? ""
        : "&from=${Uri.encodeQueryComponent(source.join("/"))}";
    var url = "${folderUrl(const [])}?type=folders"
        "&near=${day.millisecondsSinceEpoch}&limit=1$from";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return FolderMatches.read(JsonReader.fromString(response.body));
  }

  /// The photograph's own description at [imageUrl] (`<album>/<name>`, for a
  /// photograph found by a search its path below the folder searched):
  /// `GET <imageUrl>?type=json`, its faces, tags and full places included.
  ///
  /// What a search answers of a photograph is partial ([ImagePart.partial],
  /// issue #243); the viewer asks this for the photograph it shows. A refusal
  /// is thrown with the server's own sentence.
  ///
  /// With [candidates], the faces carry the persons each looks most like
  /// ([FaceInfo.candidates], issue #340): the server judges them only where
  /// they are asked for (issue #341), so only a screen that shows them asks.
  Future<ImagePart> imageDescription(String imageUrl,
      {bool candidates = false}) async {
    var url = "$imageUrl?type=json${candidates ? "&$candidatesParameter" : ""}";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    var resource = Resource.read(JsonReader.fromString(response.body));
    if (resource is! ImagePart) {
      throw VAlbumException(platformMessages.doingAsking("'$url'"));
    }
    return resource;
  }

  /// The album at [path] with the persons each face looks most like
  /// ([FaceInfo.candidates], issue #340), for the persons editor; never
  /// cached, the album itself is.
  ///
  /// The server judges the candidates only where they are asked for (issue
  /// #341): a plain answer carries the suggestions alone. `null` where the
  /// answer is no album; a refusal is thrown with the server's own sentence.
  Future<AlbumInfo?> albumCandidates(List<String> path) async {
    var url = "${jsonUrl(path)}&$candidatesParameter";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    var resource = Resource.read(JsonReader.fromString(response.body));
    return resource is AlbumInfo ? resource : null;
  }

  /// The query parameter that asks for the candidates of the faces, see
  /// [albumCandidates].
  static const String candidatesParameter = "candidates=true";

  /// Deletes the named entries of the folder at [path], see issue #109.
  ///
  /// [names] are entries of that folder, and only albums and folders: an image
  /// is taken out of an album by moving it. The same request a move is sent
  /// with, without a target — the target of a delete is the trash of the
  /// caller's space, which nobody picks.
  ///
  /// The answer carries one [MoveOutcome] per name: the name the entry now
  /// carries in the trash, or nothing where the entry held no picture at all
  /// and was therefore removed. Either way the outcome's message says what
  /// happened, in the server's own words. A refusal of the whole request — an
  /// unpaired device, a share link, a caller who may not change this folder —
  /// is thrown as a [VAlbumException] carrying its message, like every other
  /// refused write.
  Future<MoveResult> delete(List<String> path, List<String> names) =>
      _delete(path, names, "delete");

  /// What [delete] would do with the named entries of the folder at [path],
  /// with nothing done, see issue #307: the outcome of every name, carrying
  /// the photographs that other albums still show and that would move there
  /// instead of into the trash ([MoveOutcome.kept]). The question the app asks
  /// before a delete, answered by the code that deletes. A server that does
  /// not know it refuses it, which throws.
  Future<MoveResult> deleteCheck(List<String> path, List<String> names) =>
      _delete(path, names, "delete-check");

  Future<MoveResult> _delete(
    List<String> path,
    List<String> names,
    String action,
  ) async {
    var url = "${folderUrl(path)}?action=$action";
    var request = MoveRequest(
      target: "",
      names: [for (var name in names) MoveName(name: name)],
    );
    var body = StringBuffer();
    request.writeContent(jsonStringWriter(body));

    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingDeleting("'${path.join("/")}'"),
      );
    }
    return MoveResult.read(JsonReader.fromString(response.body));
  }

  /// Applies the placement rule of the folder at [path] to what is already in
  /// it, see issue #48.
  ///
  /// The rule places, it does not police: an album that was filed by hand
  /// stays where it was put until this is asked for. The answer carries one
  /// [MoveOutcome] per direct child album — the path it was filed to, or the
  /// reason it stayed. A refusal of the whole request is the server speaking
  /// and is thrown as a [VAlbumException], like every other refused write.
  Future<MoveResult> place(List<String> path) async {
    var url = "${folderUrl(path)}?action=place";
    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingFiling("'${path.join("/")}'"),
      );
    }
    return MoveResult.read(JsonReader.fromString(response.body));
  }

  /// Uploads to the album at [path] what it does not hold yet.
  ///
  /// Every file is hashed, the album is asked which of the contents it already
  /// has, and only the rest is transferred — a sync that is interrupted and
  /// retried therefore uploads only what is missing, and never duplicates a
  /// photo. The upload itself is idempotent as well, so a server that cannot
  /// answer the question is simply sent everything.
  ///
  /// The transfer itself goes out in batches of at most [UploadBatching.maxFiles]
  /// files and [UploadBatching.maxBytes] bytes (issue #63): one long socket for
  /// a hundred photos is what a locked screen kills, and a batch that arrived
  /// stays arrived. A batch that fails after others succeeded throws an
  /// [UploadInterrupted] saying how much is on the server and how much is not.
  ///
  /// [onProgress] reports one [UploadProgress] per step: the phase, how many
  /// images the server has confirmed, how many have been sent (issue #194),
  /// and the fraction the wheel shows (issue #70). One measurement, images — the batches are transport and are
  /// never reported. Hashing a hundred photos on a phone takes long enough
  /// that a dialog showing nothing at all looks hung, so the preparing counts
  /// itself out (issue #59); a caller that does not care leaves [onProgress]
  /// out, as the camera-roll sync does, which reports its own progress over
  /// its own batches, see `camera_roll.dart`.
  ///
  /// [checked] says that the caller asked the album at [path] about exactly
  /// these [files] a moment ago and was told it holds none of them: the
  /// camera-roll sync asks about a few hundred remembered hashes in one
  /// request before it reads a single photo (issue #299), and asking again
  /// for the few it then uploads would be a second request saying the same.
  /// Every file must carry its [UploadFile.sha256] then.
  ///
  /// [skipDeleted] leaves out what somebody deleted from the library and
  /// counts it in [UploadSummary.deleted] (issue #352): the camera-roll sync
  /// does not bring it back. What a person picks by hand is always sent.
  Future<UploadSummary> uploadNew(
    List<String> path,
    List<UploadFile> files, {
    void Function(UploadProgress progress)? onProgress,
    UploadHandle? handle,
    UploadBatching batching = UploadBatching.standard,
    bool waitForIndex = false,
    bool checked = false,
    bool skipDeleted = false,
  }) async {
    if (files.isEmpty) {
      return const UploadSummary(stored: 0, present: 0);
    }

    var hashed = <UploadFile>[];
    for (var file in files) {
      onProgress?.call(
        UploadProgress(
          phase: UploadPhase.preparing,
          imagesDone: hashed.length + 1,
          imagesTotal: files.length,
        ),
      );
      hashed.add(
        file.sha256 != null ? file : file.withHash(await _hashOf(file)),
      );
    }
    onProgress?.call(
      UploadProgress(
        phase: UploadPhase.asking,
        imagesDone: 0,
        imagesTotal: files.length,
      ),
    );

    var known = <String>{};
    var gone = <String>{};
    var presentIn = <String>[];
    IndexProgress? indexed;
    if (!checked) {
      try {
        var check = await checkUploads(path, [for (var f in hashed) f.sha256!]);
        known.addAll([for (var present in check.present) present.hash]);
        if (skipDeleted) {
          gone.addAll([for (var deleted in check.deleted) deleted.hash]);
        }
        indexed = check.indexed;
        // A bare name is a photo of the album that was asked; a path is a
        // photo that lies somewhere else in the library, see issue #118.
        for (var present in check.present) {
          if (present.name.contains("/") && !presentIn.contains(present.name)) {
            presentIn.add(present.name);
          }
        }
      } on VAlbumException catch (error) {
        // An older server does not know the question (404/405): it still
        // refuses a duplicate when the contents arrive, so the upload goes
        // ahead. Any other answer is the server speaking — a refusal must not
        // be followed by sending the contents anyway.
        if (error.status != 404 && error.status != 405) {
          rethrow;
        }
        if (kDebugMode) {
          print("upload check !! $error");
        }
      } catch (error) {
        // A transport failure: the upload attempt reports it in its own
        // right.
        if (kDebugMode) {
          print("upload check refused !! $error");
        }
      }
    }

    if (waitForIndex && indexed != null && indexed.done < indexed.total) {
      // The server cannot yet say which of these photos it already has
      // somewhere else, and uploading them anyway would make the second copies
      // this question exists to prevent, see issue #118. Nothing is
      // transferred and nothing failed; the caller says so and comes back.
      return UploadSummary(
        stored: 0,
        present: 0,
        remaining: files.length,
        indexed: indexed,
        deferred: true,
      );
    }

    var pending = [
      for (var file in hashed)
        if (!known.contains(file.sha256) && !gone.contains(file.sha256)) file,
    ];
    var deleted = hashed.where((file) => gone.contains(file.sha256)).length;
    var skipped = hashed.length - pending.length - deleted;
    if (pending.isEmpty) {
      // Nothing to transfer: everything the person picked is already there.
      // The wheel is full because the work is done, not because a value said
      // so — the caller closes the dialog, see issue #59.
      onProgress?.call(
        const UploadProgress(
          phase: UploadPhase.transferring,
          imagesDone: 0,
          imagesTotal: 0,
          fraction: 1,
        ),
      );
      return UploadSummary(
        stored: 0,
        present: skipped,
        presentIn: presentIn,
        indexed: indexed,
        deleted: deleted,
      );
    }

    var batches = batching.split(pending, (file) => file.length);

    var stored = 0;
    var present = skipped;
    var refused = <RefusedFile>[];
    var storedHashes = <String>[];
    var sentFiles = 0;
    var images = pending.length;
    var confirmed = 0;
    // The images sent so far, see [UploadProgress.imagesSent]: like the
    // fraction, it never runs backwards.
    var sentImages = 0;
    var reported = -1.0;
    // The fraction never runs backwards, and it reaches 1.0 exactly once, when
    // the last batch has answered: everything before that is capped at
    // [uploadProgressCeiling], because an answer is still outstanding.
    void report(
      UploadPhase phase,
      double fraction, {
      bool finished = false,
      int sent = 0,
    }) {
      var value = finished
          ? fraction.clamp(0.0, 1.0)
          : fraction.clamp(0.0, uploadProgressCeiling);
      if (value < reported) {
        value = reported;
      }
      reported = value;
      var count = sent < confirmed ? confirmed : sent;
      if (count > images) {
        count = images;
      }
      if (count > sentImages) {
        sentImages = count;
      }
      onProgress?.call(
        UploadProgress(
          phase: phase,
          imagesDone: confirmed,
          imagesTotal: images,
          fraction: value,
          imagesSent: sentImages,
        ),
      );
    }

    for (var index = 0; index < batches.length; index++) {
      var batch = batches[index];
      // The images of this batch are what its byte progress may advance the
      // wheel by — never further: what the wheel shows is bounded by what
      // [UploadProgress.imagesDone] becomes once this batch answers.
      var batchImages = batch.length;
      var batchLengths = [for (var file in batch) file.length];
      var last = index == batches.length - 1;
      report(UploadPhase.transferring, confirmed / images);

      UploadResult result;
      try {
        result = await uploadFiles(
          folderUrl(path),
          batch,
          onTransferred: (sentBytes, totalBytes) {
            var share = totalBytes <= 0 ? 1.0 : sentBytes / totalBytes;
            var within = (confirmed + batchImages * share) / images;
            // The body of the *last* batch being out is the one wait the
            // person is told about, see [uploadWaitingMessage] and issue #59;
            // between batches the image count stays on the screen.
            report(
              last && share >= 1
                  ? UploadPhase.waiting
                  : UploadPhase.transferring,
              within,
              sent:
                  confirmed + imagesSentOf(batchLengths, sentBytes, totalBytes),
            );
          },
          handle: handle,
        );
      } catch (error) {
        if (handle != null && handle.cancelled) {
          // A cancellation speaks for itself, and it says so in the words of
          // the button that was pressed.
          rethrow;
        }
        if (sentFiles == 0) {
          // Nothing arrived, so nothing is partial: a refusal is the server
          // speaking and a transport failure is the caller's own story to
          // tell, exactly as before the batches existed.
          rethrow;
        }
        var summary = UploadSummary(
          stored: stored,
          present: present,
          remaining: pending.length - sentFiles,
          refused: refused,
          deleted: deleted,
        );
        throw UploadInterrupted(
          summary: summary,
          cause: error,
          message: interruptedUploadMessage(
            platformMessages,
            cause: _uploadFailureCause(error),
            onServer: summary.onServer,
            total: summary.total,
            remaining: summary.remaining,
          ),
        );
      }

      var batchStored =
          result.files.where((file) => file.status != uploadPresent).length;
      storedHashes.addAll([
        for (var file in result.files)
          if (file.status != uploadPresent && file.hash.isNotEmpty) file.hash,
      ]);
      stored += batchStored;
      present += result.files.length - batchStored;
      refused.addAll(result.refused);
      sentFiles += batch.length;
      // Only now, with the answer in hand, are these images on the server.
      confirmed += batchImages;
      report(UploadPhase.transferring, confirmed / images, finished: last);
    }
    return UploadSummary(
      stored: stored,
      present: present,
      presentIn: presentIn,
      indexed: indexed,
      refused: refused,
      storedHashes: storedHashes,
      deleted: deleted,
    );
  }

  /// Reads the camera and the position of every photograph below [path] from
  /// the files again and fills what the sidecars lack, see issue #161.
  ///
  /// Nothing already stored is changed. An album is answered complete; a
  /// folder of folders may go on in the background, which the answer says
  /// with [ReanalyzeResult.running] (`202`).
  Future<ReanalyzeResult> reanalyze(List<String> path) async {
    var url = "${folderUrl(path)}?action=reanalyze";
    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingReanalyzing("'${path.join("/")}'"),
      );
    }
    return ReanalyzeResult.read(JsonReader.fromString(response.body));
  }

  /// Deletes the photographs of the album at [path] that are rated as trash
  /// from disk, see issue #152.
  ///
  /// An administrator's act: every photograph rated −2, group members one by
  /// one, is unlinked and leaves the album's sidecar. The answer has one
  /// outcome per photograph, and none where there was nothing to purge.
  Future<MoveResult> purge(List<String> path) => _purge(path, "purge");

  /// What [purge] would do with the album at [path], with nothing done, see
  /// [deleteCheck]: a photograph other albums still show is moved there
  /// instead of being deleted ([MoveOutcome.kept]).
  Future<MoveResult> purgeCheck(List<String> path) =>
      _purge(path, "purge-check");

  Future<MoveResult> _purge(List<String> path, String action) async {
    var url = "${folderUrl(path)}?action=$action";
    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingPurgingTrash("'${path.join("/")}'"),
      );
    }
    return MoveResult.read(JsonReader.fromString(response.body));
  }

  /// What an upload failure is called in [interruptedUploadMessage].
  ///
  /// A transport failure is a lost connection, whatever the socket layer calls
  /// it; a refusal is the server speaking, and the server's own sentence is
  /// what the user reads — without its full stop, because the message
  /// continues.
  static String _uploadFailureCause(Object error) {
    if (isTransportFailure(error)) {
      return uploadConnectionLost(platformMessages);
    }
    var message =
        error is VAlbumException ? error.message : error.toString().trim();
    message = message.trim();
    while (message.endsWith(".") || message.endsWith("!")) {
      message = message.substring(0, message.length - 1).trimRight();
    }
    return message.isEmpty ? uploadConnectionLost(platformMessages) : message;
  }

  /// The server's reason for refusing the original at [imageUrl], `null` if
  /// there is none.
  ///
  /// The viewer displays the original through `Image.network`, which opens a
  /// connection of its own and can only report *that* the picture did not
  /// load, never why. When it fails, the viewer asks this, which fetches the
  /// same URL through this client and reads the [ErrorInfo] of a refusal — a
  /// `view`-only grant answers 403 with a message meant for the user, see
  /// issue #49, and that message belongs on the screen in place of the
  /// picture.
  ///
  /// Answers `null` where the server did not refuse at all (the picture failed
  /// for another reason) and where it cannot be reached: neither is a refusal
  /// to quote.
  Future<String?> originalRefusal(String imageUrl) async {
    try {
      var response = await _http
          .get(Uri.parse(originalUrl(imageUrl)), headers: authHeaders)
          .timeout(timeout);
      if (response.statusCode < 300) {
        return null;
      }
      return failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoadingImage,
      ).message;
    } catch (_) {
      return null;
    }
  }

  /// The original of the image at [imageUrl], to be kept (issues #164,
  /// #209).
  ///
  /// [DownloadSource.open] fetches it through this client: the bearer travels
  /// in the header, which no plain anchor could carry, so a share link's
  /// `download` and a member's work alike. No [timeout] — an original may be a
  /// video of a gigabyte — and no [cache]: a copy taken is not something to be
  /// shown offline. [DownloadSource.address] is the address a browser saves it
  /// from by itself, see [originalAddress].
  DownloadSource originalDownload(String imageUrl) {
    var url = originalUrl(imageUrl);
    return DownloadSource(
      name: Uri.decodeComponent(Uri.parse(url).pathSegments.last),
      open: () => _openDownload(
        http.Request("GET", Uri.parse(url))..headers.addAll(authHeaders),
        url,
      ),
      address: () => originalAddress(url),
    );
  }

  /// The address a browser downloads the original at [url] from by itself
  /// (issue #209): signed for this device or link where the client carries a
  /// token ([signMediaUrl]), the plain one where it does not — an anonymous
  /// caller fetches what it may have without any — and asking the server, with
  /// `download=1`, to send it as an attachment under its own name.
  Future<String> originalAddress(String url) async {
    var value = token;
    var address =
        value == null || value.isEmpty ? url : (await signMediaUrl(url)).url;
    return "$address${address.contains("?") ? "&" : "?"}download=1";
  }

  /// The originals of the album at [path] named by [names], as one zip
  /// archive called [archiveName] (issues #164, #209).
  ///
  /// [DownloadSource.open] is `POST <album>/?action=zip` with a [MoveRequest]
  /// whose `target` is empty: a POST, because a selection of a few hundred
  /// camera names does not fit into a request line. The server refuses the
  /// whole request, speaking, before the first byte of the archive — thrown
  /// as a [VAlbumException]. [DownloadSource.address] asks for a download
  /// ticket instead, see [archiveAddress].
  DownloadSource archiveDownload(
    List<String> path,
    List<String> names,
    String archiveName,
  ) =>
      DownloadSource(
        name: archiveName,
        open: () {
          var url = "${folderUrl(path)}?action=zip";
          return _openDownload(
            http.Request("POST", Uri.parse(url))
              ..headers
                  .addAll({"Content-Type": "application/json", ...authHeaders})
              ..body = _namesBody(names),
            url,
          );
        },
        address: () => archiveAddress(path, names),
      );

  /// The address a browser downloads the archive of [names] in the album at
  /// [path] from by itself (issue #209).
  ///
  /// `POST <album>/?action=zip-ticket` with the request of `?action=zip`: the
  /// server checks every name exactly as the archive would be checked —
  /// throwing its sentence as a [VAlbumException] — remembers them under a
  /// ticket good for one download, ten minutes and this device or link
  /// alone, and answers a [MediaUrl] naming it. The address is spelled here,
  /// from the ticket and the signature, onto [folderUrl], the way
  /// [signMediaUrl] appends to the address it was asked for.
  Future<String> archiveAddress(List<String> path, List<String> names) async {
    var url = "${folderUrl(path)}?action=zip-ticket";
    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: _namesBody(names),
      headers: {"Content-Type": "application/json", ...authHeaders},
    ).timeout(timeout);
    if (response.statusCode != 200) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingLoading("'$url'"),
        url: url,
      );
    }
    var answer = MediaUrl.read(JsonReader.fromString(response.body));
    var ticket = Uri.parse(answer.url).queryParameters["ticket"] ?? "";
    var media = answer.media.isEmpty
        ? ""
        : "&media=${Uri.encodeQueryComponent(answer.media)}";
    return "${folderUrl(path)}?action=zip"
        "&ticket=${Uri.encodeQueryComponent(ticket)}$media";
  }

  /// The [MoveRequest] naming [names] that a download posts.
  static String _namesBody(List<String> names) {
    var request = MoveRequest(
      target: "",
      names: [for (var name in names) MoveName(name: name)],
    );
    var body = StringBuffer();
    request.writeContent(jsonStringWriter(body));
    return body.toString();
  }

  /// Sends [request] and answers its body as a stream, never collected: the
  /// chunks are handed on as they arrive (issue #209). A refusal is read —
  /// an `ErrorInfo` of a few dozen bytes — and thrown with its sentence.
  Future<DownloadStream> _openDownload(
    http.BaseRequest request,
    String url,
  ) async {
    var response = await _http.send(request);
    if (response.statusCode != 200) {
      var body = await response.stream.bytesToString();
      throw failure(
        response.statusCode,
        body,
        platformMessages.doingLoading("'${maskUrl(url)}'"),
      );
    }
    var type = response.headers["content-type"];
    return DownloadStream(
      content: response.stream,
      contentType: type == null || type.isEmpty
          ? "application/octet-stream"
          : type.split(";").first.trim(),
      length: response.contentLength,
    );
  }

  /// The share links covering the folder at [path], the nearest one first
  /// (issue #51).
  ///
  /// Answerable only for the owner of the space the folder lies in (and for
  /// the administrator), exactly as for the grants — and no answer ever
  /// carries a token: the token is shown once, when the link is made.
  Future<ShareLinkList> shares(List<String> path) async {
    var url = "${folderUrl(path)}?type=shares";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return ShareLinkList.read(JsonReader.fromString(response.body));
  }

  /// Creates a share link on the folder at [path], answering it **with** its
  /// token (issue #51).
  ///
  /// The owner and the path of the link come from the URL; the body carries
  /// the label, the expiry, the privacy ceiling, the rating floor and the
  /// rights. The token travels back exactly once — the server keeps its hash
  /// and can never show it again, so what this answers is shown to the user
  /// there and then and stored nowhere.
  Future<ShareLinkCreated> share(List<String> path, ShareLink link) async {
    var url = "${folderUrl(path)}?action=share";
    var response = await _postJson(url, link);
    return ShareLinkCreated.read(JsonReader.fromString(response));
  }

  /// Withdraws the share link of the given id from the folder at [path].
  ///
  /// Only the id travels: the server knows the rest, and refuses an id that
  /// is not a link covering this folder with a 404.
  Future<ShareLinkList> unshare(List<String> path, String id) async {
    var url = "${folderUrl(path)}?action=unshare";
    var response = await _postJson(url, ShareLink(id: id));
    return ShareLinkList.read(JsonReader.fromString(response));
  }

  /// Sends one recipient of a personal link a fresh link of their own
  /// (issue #198's `resend`): the earlier one is void from then on, and the
  /// answer carries the one fresh [RecipientLink].
  Future<ShareLinkCreated> resend(
    List<String> path,
    String link,
    String contact,
  ) async {
    var url = "${folderUrl(path)}?action=resend";
    var response = await _postBody(
      url,
      _jsonOf(ShareResend(link: link, contact: contact).writeContent),
    );
    return ShareLinkCreated.read(JsonReader.fromString(response));
  }

  /// The contacts of this space (issue #198), answered to every signed-in
  /// member: who a personal link can be sent to, see
  /// `recipient_chooser.dart`.
  Future<ContactList> contacts() async {
    var url = "${folderUrl(const [])}?type=contacts";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return ContactList.read(JsonReader.fromString(response.body));
  }

  /// Shuts the contact out of one personal link, or lets them in again
  /// (issue #198's `shut-out`, offered by #203's link list); answers the link
  /// as the list shows it.
  Future<ShareLinkList> shutOut(
    List<String> path,
    String link,
    String contact,
    bool shutOut,
  ) async {
    var url = "${folderUrl(path)}?action=shut-out";
    var response = await _postBody(
      url,
      _jsonOf(
        ContactShutOut(
          link: link,
          contact: contact,
          shutOut: shutOut,
        ).writeContent,
      ),
    );
    return ShareLinkList.read(JsonReader.fromString(response));
  }

  /// Every share link of the space (issue #269): all of them for an
  /// administrator, the caller's own for a member who may share, expired ones
  /// included; a member without the share flag is refused with the reason.
  /// Each carries its folder's title, the labels of its album and how many
  /// photos came in through it — never a token.
  Future<ShareLinkList> spaceShares() async {
    var url = "${folderUrl(const [])}?type=space-shares";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return ShareLinkList.read(JsonReader.fromString(response.body));
  }

  /// Changes the options of the share link [link] names by its id, in place
  /// (issue #269): its label, expiry, rights, privacy ceiling, rating floor
  /// and the label whose photos it shows, each as given. The token stays the
  /// same. Asked at the root of the space, which reaches every link of it;
  /// answers the link as [spaceShares] lists it.
  Future<ShareLinkList> editShare(ShareLink link) async {
    var url = "${folderUrl(const [])}?action=edit-share";
    var response = await _postJson(url, link);
    return ShareLinkList.read(JsonReader.fromString(response));
  }

  /// Takes [contact] off the recipients of the addressed link [link] (issue
  /// #269): their own link stops working, every other recipient's keeps
  /// working; answers the link as [spaceShares] lists it.
  Future<ShareLinkList> removeRecipient(String link, String contact) async {
    var url = "${folderUrl(const [])}?action=remove-recipient";
    var response = await _postBody(
      url,
      _jsonOf(RecipientRemove(link: link, contact: contact).writeContent),
    );
    return ShareLinkList.read(JsonReader.fromString(response));
  }

  /// Shuts the contact out of every link of the space, or lets them in again
  /// (issue #198's `block-contact`); answers the contact.
  Future<Contact> blockContact(String contact, bool shutOut) => _postContact(
        "block-contact",
        _jsonOf(
            ContactShutOut(contact: contact, shutOut: shutOut).writeContent),
      );

  /// Gives a contact another name in the space (issue #203); answers the
  /// contact.
  Future<Contact> renameContact(String contact, String name) => _postContact(
        "rename-contact",
        _jsonOf(ContactRename(contact: contact, name: name).writeContent),
      );

  /// Ends one browser session of a contact, or every one where [session] is
  /// empty (issue #203); answers the contact.
  Future<Contact> endContactSession(String contact, {String session = ""}) =>
      _postContact(
        "end-contact-session",
        _jsonOf(
          ContactSessionEnd(contact: contact, session: session).writeContent,
        ),
      );

  /// Deletes a contact from the space (issue #203); answers the contact as
  /// it was.
  Future<Contact> deleteContact(String contact) => _postContact(
        "delete-contact",
        _jsonOf(ContactDelete(contact: contact).writeContent),
      );

  /// Posts one of the contact requests of the space, answering a [Contact].
  Future<Contact> _postContact(String action, String body) async {
    var url = "${folderUrl(const [])}?action=$action";
    var response = await _postBody(url, body);
    return Contact.read(JsonReader.fromString(response));
  }

  /// Everything shared with the contact of this client, issue #267: the
  /// overview's one request (`?type=shared`), asked with the contact
  /// credential and [sharedAll]. A caller the server does not recognise is
  /// refused with the sign-in offer ([VAlbumException.identify]), a member's
  /// device with `409`.
  Future<SharedWithYou> sharedWithYou() async {
    var url = "${folderUrl(const [])}?type=shared";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return SharedWithYou.read(JsonReader.fromString(response.body));
  }

  /// Issues the given contact their own link to the overview of everything
  /// shared with them (issue #267), voiding the one before; with [withdraw]
  /// voids it without a new one. Asked by a member who manages the contacts.
  Future<OverviewLink> overviewLink(String contact,
      {bool withdraw = false}) async {
    var url = "${folderUrl(const [])}?action=overview-link";
    var response = await _postBody(
      url,
      _jsonOf(OverviewLinkRequest(contact: contact, withdraw: withdraw)
          .writeContent),
    );
    return OverviewLink.read(JsonReader.fromString(response));
  }

  /// Signs the contact of this session out of every other browser (issue
  /// #203): "Also signed in on n other browsers — sign out others". Asked
  /// in a session of a personal link only; answers how many were ended.
  Future<int> endOtherSessions() async {
    var url = "${folderUrl(const [])}?action=end-other-sessions";
    var response = await _postBody(url, "{}");
    return OtherSessionsEnded.read(JsonReader.fromString(response)).ended;
  }

  /// Signs the contact of this session out of this very browser: "Not you?
  /// Switch person" ends the session on the server before the browser
  /// forgets its credential, so that no orphaned session keeps counting as
  /// "another browser" (issue #203). Asked in a session of a personal link
  /// only; answers how many were ended, one or none.
  Future<int> endOwnSession() async {
    var url = "${folderUrl(const [])}?action=end-own-session";
    var response = await _postBody(url, "{}");
    return OtherSessionsEnded.read(JsonReader.fromString(response)).ended;
  }

  /// The first open of a recipient's own link (issue #198): the link
  /// identifies the recipient once, and the answer recognises them from then
  /// on. Sent with the recipient's token as the bearer.
  Future<ContactCredential> identify(ContactIdentify request) =>
      _postCredential("identify", _jsonOf(request.writeContent));

  /// Asks the server to mail a code proving an address (issue #199).
  Future<EmailProofSent> proveEmail(EmailProof request) async {
    var url = "${folderUrl(const [])}?action=prove-email";
    var response = await _postBody(url, _jsonOf(request.writeContent));
    return EmailProofSent.read(JsonReader.fromString(response));
  }

  /// Proves an address with the mailed code (issue #199).
  Future<ContactCredential> verifyEmail(EmailVerify request) =>
      _postCredential("verify-email", _jsonOf(request.writeContent));

  /// Starts a sign-in through OpenID Connect (issue #200): the page then
  /// navigates to [OidcStarted.url] and keeps [OidcStarted.binding].
  Future<OidcStarted> oidcStart(OidcStart request) async {
    var url = "${folderUrl(const [])}?action=oidc-start";
    var response = await _postBody(url, _jsonOf(request.writeContent));
    return OidcStarted.read(JsonReader.fromString(response));
  }

  /// Finishes a sign-in through OpenID Connect with the code the callback
  /// put behind `#oidc=` (issue #200).
  Future<ContactCredential> oidcExchange(OidcExchange request) =>
      _postCredential("oidc-exchange", _jsonOf(request.writeContent));

  /// Signs in on a personal link with a code of an authenticator app (issue
  /// #208), answering the credential a right code issues.
  Future<ContactCredential> totpVerify(TotpCode request) =>
      _postCredential("totp-verify", _jsonOf(request.writeContent));

  /// Starts setting up an authenticator app for the contact of this session
  /// (issue #208): the secret is pending until [totpConfirm].
  Future<TotpSetup> totpSetup() async {
    var url = "${folderUrl(const [])}?action=totp-setup";
    var response = await _postBody(url, "{}");
    return TotpSetup.read(JsonReader.fromString(response));
  }

  /// Confirms the authenticator app being set up by one of its codes (issue
  /// #208); answers the contact's ways to sign in.
  Future<ContactSignIns> totpConfirm(String code) =>
      _postSignIns("totp-confirm", _jsonOf(TotpCode(code: code).writeContent));

  /// Removes one of the contact's own ways to sign in (issue #208).
  Future<ContactSignIns> removeSignIn(String method, {String id = ""}) =>
      _postSignIns(
        "remove-sign-in",
        _jsonOf(SignInRemove(method: method, id: id).writeContent),
      );

  /// Removes a way a member signs in, as the administrator (issue #233):
  /// their authenticator app, a passkey, an address; answers the users.
  Future<UserList> removeUserSignIn(
    String user,
    String method, {
    String id = "",
  }) async {
    var url = "${folderUrl(const [])}?action=remove-user-sign-in";
    var response = await _postBody(
      url,
      _jsonOf(SignInRemove(user: user, method: method, id: id).writeContent),
    );
    return UserList.read(JsonReader.fromString(response));
  }

  /// Removes a way a contact signs in, as a member who manages the contacts
  /// (issue #208); answers the contact.
  Future<Contact> removeContactSignIn(
    String contact,
    String method, {
    String id = "",
  }) =>
      _postContact(
        "remove-contact-sign-in",
        _jsonOf(
          SignInRemove(contact: contact, method: method, id: id).writeContent,
        ),
      );

  /// Starts registering a passkey for the contact of this session (issue
  /// #204): the options for `navigator.credentials.create`.
  Future<PasskeyOptions> passkeyRegisterStart() =>
      _postPasskeyOptions("passkey-register-start");

  /// Stores the passkey the browser made (issue #204); answers the contact's
  /// ways to sign in.
  Future<ContactSignIns> passkeyRegister(PasskeyResponse request) =>
      _postSignIns("passkey-register", _jsonOf(request.writeContent));

  /// Starts a sign-in with a passkey on a personal link (issue #204): the
  /// options for `navigator.credentials.get`.
  Future<PasskeyOptions> passkeyStart() => _postPasskeyOptions("passkey-start");

  /// Signs in with the passkey the browser used (issue #204), answering the
  /// credential.
  Future<ContactCredential> passkeyVerify(PasskeyResponse request) =>
      _postCredential("passkey-verify", _jsonOf(request.writeContent));

  Future<PasskeyOptions> _postPasskeyOptions(String action) async {
    var url = "${folderUrl(const [])}?action=$action";
    var response = await _postBody(url, "{}");
    return PasskeyOptions.read(JsonReader.fromString(response));
  }

  Future<ContactSignIns> _postSignIns(String action, String body) async {
    var url = "${folderUrl(const [])}?action=$action";
    var response = await _postBody(url, body);
    return ContactSignIns.read(JsonReader.fromString(response));
  }

  /// Posts one of the requests answering a [ContactCredential].
  Future<ContactCredential> _postCredential(String action, String body) async {
    var url = "${folderUrl(const [])}?action=$action";
    var response = await _postBody(url, body);
    return ContactCredential.read(JsonReader.fromString(response));
  }

  /// Posts the given share link as JSON, answering the body of the answer.
  Future<String> _postJson(String url, ShareLink value) =>
      _postBody(url, _jsonOf(value.writeContent));

  /// Posts the given invitation as JSON, answering the body of the answer.
  Future<String> _postInvitation(String url, Invitation value) =>
      _postBody(url, _jsonOf(value.writeContent));

  /// The JSON a model object writes, as a string.
  static String _jsonOf(void Function(JsonSink) write) {
    var body = StringBuffer();
    write(jsonStringWriter(body));
    return body.toString();
  }

  /// Posts [body] as JSON, answering the body of the answer.
  Future<String> _postBody(String url, String body) async {
    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body,
      headers: {"Content-Type": "application/json", ...authHeaders},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return response.body;
  }

  /// The people of this space, the register of issue #125.
  ///
  /// Space-level, so it is asked of the data root and not of an album: a
  /// person is the same person in every album, and the face editor of issue
  /// #126 loads the list once and names its groups from it. A share link is
  /// refused with a 403 and an anonymous caller with a 401, each carrying the
  /// server's own sentence.
  Future<PersonList> people() async {
    var url = "${folderUrl(const [])}?type=people";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return PersonList.read(JsonReader.fromString(response.body));
  }

  /// The photographs of this space lying in more than one album (#220).
  ///
  /// Space-level, asked of the data root: every copy one the caller may see,
  /// a content seen in one album only being no group. Read-only. A share link
  /// and an anonymous caller are refused with a 403 carrying the server's own
  /// sentence.
  Future<DuplicateList> duplicates() async {
    var url = "${folderUrl(const [])}?type=duplicates";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return DuplicateList.read(JsonReader.fromString(response.body));
  }

  /// The shots of the same scenery in several albums of this space (#257),
  /// the overview beside [duplicates].
  ///
  /// Space-level, asked of the data root, read-only: every photograph one the
  /// caller may see, a group seen in fewer than two albums being none. A
  /// share link and an anonymous caller are refused with a 403 carrying the
  /// server's own sentence, exactly as for the duplicates.
  Future<SimilarList> similar() async {
    var url = "${folderUrl(const [])}?type=similar";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return SimilarList.read(JsonReader.fromString(response.body));
  }

  /// How far the server has got preparing the albums of this space in the
  /// background (#236): albums done of all, the step and folder it is at, the
  /// videos still waiting and the last failure.
  ///
  /// The administrator's question: everybody else is refused with the
  /// server's own sentence. Read-only, and cheap enough to ask every few
  /// seconds.
  Future<CatchUpStatus> catchUp() async {
    var url = "${folderUrl(const [])}?type=catch-up";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return CatchUpStatus.read(JsonReader.fromString(response.body));
  }

  /// Everything the server of this space is doing, waiting for and failing
  /// at (issue #305): the whole of it for an administrator, that the caller
  /// is none for a member; a share link and an anonymous caller are refused
  /// with the server's own sentence.
  Future<StatusInfo> status() async {
    var url = "${folderUrl(const [])}?type=status";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return StatusInfo.read(JsonReader.fromString(response.body));
  }

  /// Marks the problems of the server named by [ids] as seen — every one
  /// where [all] (issue #305) — and answers the status as it is then. The
  /// marks are the space's, shared by its administrators.
  Future<StatusInfo> markStatusSeen({
    List<String> ids = const [],
    bool all = false,
  }) async {
    var url = "${folderUrl(const [])}?action=status-seen";
    var response = await _postBody(
      url,
      _jsonOf(
        StatusSeen(ids: [for (var id in ids) StatusKey(id: id)], all: all)
            .writeContent,
      ),
    );
    return StatusInfo.read(JsonReader.fromString(response));
  }

  /// Tries again now what the server's problem of [id] failed at (issue
  /// #305), and answers the status as it is then.
  Future<StatusInfo> retryStatus(String id) async {
    var url = "${folderUrl(const [])}?action=status-retry";
    var response =
        await _postBody(url, _jsonOf(StatusRetry(id: id).writeContent));
    return StatusInfo.read(JsonReader.fromString(response));
  }

  /// The settings of this space (issue #297): its name, whether visitors
  /// see its public photos, its faces, its map, its time zone and its inbox,
  /// with what the server knows around them (why a switch decides nothing
  /// here, the defaults).
  ///
  /// The administrator's question: everybody else is refused with the
  /// server's own sentence.
  Future<SpaceSettings> spaceSettings() async {
    var url = "${folderUrl(const [])}?type=space-settings";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return SpaceSettings.read(JsonReader.fromString(response.body));
  }

  /// Stores the settings of this space, answering them as they are then
  /// (issue #297); they take effect at once, without a restart.
  ///
  /// A refusal is the server speaking — a time zone it does not know, a map
  /// without the place of the position, a member who is no administrator —
  /// and is thrown as a [VAlbumException] carrying that sentence; nothing is
  /// stored then.
  Future<SpaceSettings> saveSpaceSettings(SpaceSettings settings) async {
    var url = "${folderUrl(const [])}?action=space-settings";
    var response = await _postBody(url, _jsonOf(settings.writeContent));
    return SpaceSettings.read(JsonReader.fromString(response));
  }

  /// How many photographs the caller is shown on opening the folder at
  /// [path], `GET <folder>/?type=image-count` (issue #286): the count a
  /// listing tile does not carry -- a collection's, whose references the
  /// server resolves for it only when asked.
  ///
  /// A folder the caller may not open is refused as opening it would be.
  Future<int> imageCount(List<String> path) async {
    var url = "${folderUrl(path)}?type=image-count";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return ImageCount.read(JsonReader.fromString(response.body)).count;
  }

  /// What arrived from others, the bell of issue #268: the entries, the
  /// unread first; with [countOnly] just how many are unread — the one small
  /// request the app polls.
  ///
  /// A member's question: a share link, a contact and an anonymous caller are
  /// refused with the server's own sentence. Asking marks nothing as read.
  Future<NewsInfo> news({bool countOnly = false}) async {
    var url =
        "${folderUrl(const [])}?type=${countOnly ? "news-count" : "news"}";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return NewsInfo.read(JsonReader.fromString(response.body));
  }

  /// Marks the entries of the bell named by [keys] as read — or every entry
  /// where [all] (issue #268) — and answers the bell as it is then. The
  /// state is the member's on the server, the same on all their devices.
  Future<NewsInfo> markNewsRead({
    List<String> keys = const [],
    bool all = false,
  }) async {
    var url = "${folderUrl(const [])}?action=news-read";
    var response = await _postBody(
      url,
      _jsonOf(
        NewsRead(keys: [for (var key in keys) NewsKey(id: key)], all: all)
            .writeContent,
      ),
    );
    return NewsInfo.read(JsonReader.fromString(response));
  }

  /// Adds a person of [name] to the register, answering them (issue #125).
  ///
  /// Immediate and space-level: naming a group of faces in the editor creates
  /// the person at once — it is not a change to the album and is therefore
  /// not part of what the album's Save writes back. A name somebody already
  /// carries is refused with the server's own sentence (409).
  Future<Person> createPerson(String name) async {
    var url = "${folderUrl(const [])}?action=create-person";
    var response = await _postBody(
      url,
      _jsonOf(PersonCreate(name: name).writeContent),
    );
    return Person.read(JsonReader.fromString(response));
  }

  /// Renames the person of [id], answering them (issue #125).
  ///
  /// Everywhere at once: the name lives in the register and the albums carry
  /// the id, so nothing of the library is rewritten and every album shows the
  /// new name the next time it is read.
  Future<Person> renamePerson(String id, String name) async {
    var url = "${folderUrl(const [])}?action=rename-person";
    var response = await _postBody(
      url,
      _jsonOf(PersonRename(id: id, name: name).writeContent),
    );
    return Person.read(JsonReader.fromString(response));
  }

  /// Merges the person [from] into the person [into], answering the survivor.
  ///
  /// The merged-away id becomes an alias of the survivor, so a tag naming it
  /// goes on resolving and no album is rewritten, see issue #125.
  Future<Person> mergePersons(String into, String from) async {
    var url = "${folderUrl(const [])}?action=merge-persons";
    var response = await _postBody(
      url,
      _jsonOf(PersonMerge(into: into, from: from).writeContent),
    );
    return Person.read(JsonReader.fromString(response));
  }

  /// Links the person of [id] to the member [user], answering them (#128).
  ///
  /// The empty [user] unlinks. The link is stored in one place — `Person.user`
  /// — and answered from both ends, so nothing of it is buffered here: it is
  /// not a change to an album, and this build posts it the moment it is asked
  /// for, exactly as a rename is posted.
  ///
  /// Who may: an administrator links anybody to anybody, a member with `edit`
  /// links a person to themselves alone and unlinks only the person carrying
  /// their own name. Every refusal — 403 for somebody else's link, 409 for a
  /// member another person already claims — arrives as a [VAlbumException]
  /// carrying the server's own sentence.
  Future<Person> linkPerson(String id, String user) async {
    var url = "${folderUrl(const [])}?action=link-person";
    var response = await _postBody(
      url,
      _jsonOf(PersonLink(id: id, user: user).writeContent),
    );
    return Person.read(JsonReader.fromString(response));
  }

  /// Stores what somebody decided about the faces of the album at [path].
  ///
  /// The whole delta in one request, all or nothing (issue #125): the face
  /// editor buffers what was dragged, named and rejected and posts it here
  /// when Save is pressed. Every assignment names an image of this album and
  /// the [FaceInfo.index] of the answer the editor read, never a box — so a
  /// client can neither invent a face nor place one.
  ///
  /// The answer is the album as this caller is answered it, and it is read
  /// here for what it is worth: `null` where it is not an album this build can
  /// read. The editor fetches the album again anyway — a refusal is the thing
  /// that has to arrive, and it arrives as the thrown [VAlbumException]
  /// carrying the server's own message, like every other refused write.
  Future<AlbumInfo?> tagFaces(
    List<String> path,
    List<FaceAssignment> assignments,
  ) async {
    var url = "${folderUrl(path)}?action=tag-faces";
    var response = await _postBody(
      url,
      _jsonOf(TagFaces(faces: assignments).writeContent),
    );
    try {
      var resource = Resource.read(JsonReader.fromString(response));
      return resource is AlbumInfo ? resource : null;
    } catch (_) {
      // Whatever came back, the decisions are stored: what this client does
      // next is ask for the album, not argue about the answer's spelling.
      return null;
    }
  }

  /// Stores the crop of the photograph [name] of the album at [path], at once
  /// (issue #212): `?action=crop` with the part carrying the name and the
  /// crop, `null` taking the crop away.
  ///
  /// An action and not the album's `PUT`, because the crop is written while
  /// the album may be open in an edit session with unsaved changes, which a
  /// `PUT` would store along with it. The answer is the album as this caller
  /// is answered it, `null` where it cannot be read; a refusal arrives as the
  /// thrown [VAlbumException] carrying the server's own sentence.
  Future<AlbumInfo?> cropImage(
    List<String> path,
    String name,
    Crop? crop,
  ) async {
    var url = "${folderUrl(path)}?action=crop";
    var response = await _postBody(
      url,
      _jsonOf(ImagePart(name: name, crop: crop).writeTo),
    );
    try {
      var resource = Resource.read(JsonReader.fromString(response));
      return resource is AlbumInfo ? resource : null;
    } catch (_) {
      return null;
    }
  }

  /// Stores the moment [millis] the poster of the video [name] of the album
  /// at [path] shows, at once (issue #285): `?action=poster` with the part
  /// carrying the name and the moment, `0` taking it away (the first frame
  /// again).
  ///
  /// An action and not the album's `PUT` for the reason [cropImage] gives;
  /// the `PUT` keeps the stored poster whatever it carries. The answer is the
  /// album as this caller is answered it, `null` where it cannot be read; a
  /// refusal arrives as the thrown [VAlbumException] carrying the server's own
  /// sentence.
  Future<AlbumInfo?> posterVideo(
    List<String> path,
    String name,
    int millis,
  ) async {
    var url = "${folderUrl(path)}?action=poster";
    var response = await _postBody(
      url,
      _jsonOf(ImagePart(
        name: name,
        poster: millis > 0 ? VideoPoster(millis: millis) : null,
      ).writeTo),
    );
    try {
      var resource = Resource.read(JsonReader.fromString(response));
      return resource is AlbumInfo ? resource : null;
    } catch (_) {
      return null;
    }
  }

  /// Moves or resizes the boxes of answered faces of the album at [path]
  /// (issue #157).
  ///
  /// `?action=adjust-faces`, the same [TagFaces] message as [tagFaces] and the
  /// same rights: here every assignment names a face by its [FaceInfo.index]
  /// *and* carries its new box, in the frame the faces are answered in, with
  /// the decision the face is to stand under at that box. A separate action,
  /// because under `tag-faces` a box beside the default index `0` has meant
  /// "mark a face here" since issue #147. The answer is read like the one of
  /// [tagFaces]; a refusal arrives as the thrown [VAlbumException].
  Future<AlbumInfo?> adjustFaces(List<String> path, TagFaces request) async {
    var url = "${folderUrl(path)}?action=adjust-faces";
    var response = await _postBody(url, _jsonOf(request.writeContent));
    try {
      var resource = Resource.read(JsonReader.fromString(response));
      return resource is AlbumInfo ? resource : null;
    } catch (_) {
      return null;
    }
  }

  /// Renames the label [from] of the album at [path] to [to] on every
  /// photograph carrying it, or takes it off every one where [to] is empty
  /// (issue #213): `?action=relabel` with a [LabelChange].
  ///
  /// An action and not the album's `PUT`, because the server has to know that
  /// it is a rename: a share link showing the label follows it to the new
  /// name. The answer is the album as this caller is answered it, `null`
  /// where it cannot be read; a refusal arrives as the thrown
  /// [VAlbumException] carrying the server's own sentence.
  Future<AlbumInfo?> relabel(List<String> path, String from, String to) async {
    var url = "${folderUrl(path)}?action=relabel";
    var response = await _postBody(
      url,
      _jsonOf(LabelChange(from: from, to: to).writeContent),
    );
    try {
      var resource = Resource.read(JsonReader.fromString(response));
      return resource is AlbumInfo ? resource : null;
    } catch (_) {
      return null;
    }
  }

  /// The devices this caller is signed in on (issue #55).
  ///
  /// Always the caller's *own* devices: the administrator manages the users of
  /// this server, not other people's phones. A share link is refused with a
  /// 403, an anonymous caller and an invitation bearer with a 401 — each
  /// carrying the server's own sentence.
  Future<DeviceList> devices() async {
    var url = "${folderUrl(const [])}?type=devices";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return DeviceList.read(JsonReader.fromString(response.body));
  }

  /// Signs the device of the given id out, answering the ones that remain.
  ///
  /// Only the id travels: the server knows the rest, and answers a device that
  /// is not one of the caller's own with a 404. Naming the *asking* device is
  /// allowed and is how a device signs itself out for good — the token this
  /// client holds proves nothing from then on, so the caller drops it, see
  /// `ServerSettings.signOut`.
  Future<DeviceList> unpair(String id) async {
    var url = "${folderUrl(const [])}?action=unpair";
    var response = await _postBody(
      url,
      _jsonOf(DeviceEntry(id: id).writeContent),
    );
    return DeviceList.read(JsonReader.fromString(response));
  }

  /// A code to type on a further device of one's own (issue #65).
  ///
  /// Adding a device is not inviting somebody, and the wire says so: the
  /// answer is eight characters and an expiry, never a link and never a token
  /// that is a bearer anywhere. Whoever types it is signed in *as this
  /// caller*, so the code lives ten minutes, works once, and the device it
  /// pairs shows up in [devices] at once, where it can be signed out again.
  ///
  /// Without [userName] the request needs no body: whom the code signs in and
  /// which device asked the server reads from this client's token. Refused
  /// with the server's own sentence for a share link (403) and for a caller
  /// that is no device (401).
  ///
  /// [userName] names somebody else, which only an administrator may do: the
  /// *recovery code* of issue #89, for a person who cleared their browser or
  /// reinstalled the app and has no device left. It is the same code with the
  /// same ten minutes and the same single use, and it dies with the
  /// administrator's device that made it.
  Future<DeviceCodeCreated> deviceCode({String userName = ""}) async {
    var url = "${folderUrl(const [])}?action=device-code";
    var response = await _postBody(
      url,
      _jsonOf(DeviceCodeRequest(userName: userName).writeContent),
    );
    return DeviceCodeCreated.read(JsonReader.fromString(response));
  }

  /// The caller's own backup code: the way back from the last sign-out
  /// (issue #92).
  ///
  /// The same wire shape as [deviceCode] and deliberately so — a code, not a
  /// second credential system. Two values differ: it is sixteen characters
  /// instead of eight, and its expiry is **empty**, which means it never runs
  /// out. It is still single-use, it is still typed into the one sign-in
  /// field, and it is answered exactly once: the server keeps the hash and
  /// can never show it again.
  ///
  /// Always for the caller themselves, and one at a time: this call withdraws
  /// the code the caller had. Refused with the server's own sentence for a
  /// share link (403) and for a caller that is no device (401).
  Future<DeviceCodeCreated> backupCode() async {
    var url = "${folderUrl(const [])}?action=backup-code";
    var response = await _postBody(url, "");
    return DeviceCodeCreated.read(JsonReader.fromString(response));
  }

  /// Withdraws the caller's own backup code, answering the devices that
  /// remain (issue #92).
  ///
  /// The answer is a [DeviceList] whose [DeviceList.backupCodeCreated] is
  /// empty again, exactly as [unpair] answers what is left. A caller who has
  /// none is refused with the server's own sentence (404).
  Future<DeviceList> revokeBackupCode() async {
    var url = "${folderUrl(const [])}?action=revoke-backup-code";
    var response = await _postBody(url, "");
    return DeviceList.read(JsonReader.fromString(response));
  }

  /// Who is in this space, and what each of them may do (issues #83/#85).
  ///
  /// The administrator's question: a user's permission is the same in every
  /// album of the space, so this list *is* the sharing of the space. Everybody
  /// else is refused with the server's own sentence.
  Future<UserList> users() async {
    var url = "${folderUrl(const [])}?type=users";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return UserList.read(JsonReader.fromString(response.body));
  }

  /// Sets what one user of this space may do and see, answering the whole
  /// list (issue #83).
  ///
  /// The administrator's decision, and the only way a permission changes.
  /// A refusal is the server speaking — the last administrator may not be
  /// demoted, and it says so — and is thrown as a [VAlbumException] carrying
  /// that sentence.
  Future<UserList> setPermission(UserPermission permission) async {
    var url = "${folderUrl(const [])}?action=set-permission";
    var response = await _postBody(url, _jsonOf(permission.writeContent));
    return UserList.read(JsonReader.fromString(response));
  }

  /// Removes the user of the given name with their devices, answering the
  /// remaining users (issue #83).
  ///
  /// Their tokens stop working at once. Nothing of theirs leaves the album
  /// tree: what they uploaded belongs to the space, and their name stays in
  /// its attribution — which is what the confirmation says before this is
  /// sent, see the users section of the settings.
  Future<UserList> removeUser(String name) async {
    var url = "${folderUrl(const [])}?action=remove-user";
    var response = await _postBody(
      url,
      _jsonOf(MemberName(name: name).writeContent),
    );
    return UserList.read(JsonReader.fromString(response));
  }

  /// Issues an invitation, answering its token exactly once (issue #52).
  ///
  /// An invitation creates a *user*, so it names no path and is asked of the
  /// data root: the body says only what the accepting person becomes — the
  /// [Invitation.role] (`member` or `guest`), an [Invitation.note] for the
  /// inviter's own list and the [Invitation.expires] instant. The answer
  /// carries the token and the URL the app is served under for it; the server
  /// keeps only a hash and can never show either again.
  ///
  /// Refused with the server's own reason for a guest, and for a member on a
  /// server started with `--invite admin`.
  Future<InvitationCreated> invite(Invitation invitation) async {
    var url = "${folderUrl(const [])}?action=invite";
    var response = await _postInvitation(url, invitation);
    return InvitationCreated.read(JsonReader.fromString(response));
  }

  /// The invitations this caller issued, the admin's being all of them.
  ///
  /// What the open-invitations section of the settings shows, see issue #55;
  /// [uninvite] answers the same list.
  Future<InvitationList> invitations() async {
    var url = "${folderUrl(const [])}?type=invitations";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    return InvitationList.read(JsonReader.fromString(response.body));
  }

  /// Withdraws the invitation of the given id.
  ///
  /// The record is kept and marked withdrawn — a user it already created is
  /// untouched — and the token is refused from then on. Only the issuer and
  /// the admin may; anybody else is told that there is no such invitation.
  Future<InvitationList> uninvite(String id) async {
    var url = "${folderUrl(const [])}?action=uninvite";
    var response = await _postInvitation(url, Invitation(id: id));
    return InvitationList.read(JsonReader.fromString(response));
  }

  /// Signs in on this device, returning the token the server issued.
  ///
  /// The token is what makes the app a known caller; store it with the server
  /// settings and hand it to [withToken]. Throws a [VAlbumException] carrying
  /// the server's reason when the code does not work or the name is not the
  /// one the server holds.
  ///
  /// [deviceCode] is the one way in since issue #89: a single-use code that
  /// adds this device to one user — the one the server printed at start-up for
  /// the administrator of a space nobody signed into yet, one shown on a
  /// device that is already signed in (issue #65), or a recovery code from an
  /// administrator. Which of them it is is the server's business, never this
  /// client's.
  ///
  /// [userName] is a check where the code's user has a name — the server
  /// refuses a name that is not theirs — and a *choice* where they have none:
  /// the server answers `400` with [VAlbumException.status] and its own
  /// sentence, the app asks, and the sign-in is sent again with the name.
  ///
  /// [invitation] is the other way in (issue #52): accepting an invitation
  /// *is* pairing, so a live invitation token takes the place of the code and
  /// the [userName] is then the name of the user to create — required, and
  /// refused where it is taken. The request carries one or the other; a
  /// request carrying both is read by the server as an invitation.
  ///
  /// Never carries the device's own token: a sign-in is how a device *gets*
  /// one, and an invitation token is a bearer for nothing but `?type=auth`.
  ///
  /// A member who has no code at hand signs in with what they set up (issue
  /// #233): [totpCode] is a code of their authenticator app, [userName] then
  /// their name or a proven e-mail address of theirs; [passkey] answers the
  /// ceremony [passkeyStart] started without a link. Success is the same
  /// [PairResponse] either way.
  Future<PairResponse> pair({
    required String deviceName,
    String userName = "",
    String invitation = "",
    String deviceCode = "",
    String totpCode = "",
    PasskeyResponse? passkey,
  }) async {
    var url = "${folderUrl(const [])}?action=pair";
    var request = PairRequest(
      deviceName: deviceName,
      userName: userName,
      invitation: invitation,
      deviceCode: deviceCode,
      totpCode: totpCode,
      passkey: passkey,
    );
    var body = StringBuffer();
    request.writeContent(jsonStringWriter(body));

    var response = await _http.post(
      Uri.parse(url),
      encoding: Encoding.getByName("utf-8"),
      body: body.toString(),
      headers: const {"Content-Type": "application/json"},
    );
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingSigningIn("'$url'"),
      );
    }
    return PairResponse.read(JsonReader.fromString(response.body));
  }

  /// What this client is allowed to do on the server, and as whom.
  ///
  /// Answered by every server, signed in or not: this is how the app learns
  /// that it must sign in before it can change anything, and who this device
  /// is signed in as (issue #45).
  Future<AuthInfo> authInfo() async {
    var url = "${folderUrl(const [])}?type=auth";
    var response = await _http.get(Uri.parse(url), headers: authHeaders);
    if (response.statusCode >= 300) {
      throw failure(
        response.statusCode,
        response.body,
        platformMessages.doingAsking("'$url'"),
      );
    }
    // The answer an unknown path is served with is HTML, not auth data, see
    // [parseResource]: that is the wrong server URL speaking, not a bug.
    try {
      return AuthInfo.read(JsonReader.fromString(response.body));
    } catch (_) {
      throw notAlbumData(url);
    }
  }

  /// The exception for a refused request.
  ///
  /// A server that refuses says why: the body of a refusal is an [ErrorInfo]
  /// whose message is meant for the user, so that is what the exception
  /// carries. Only where there is no such body does the status have to do.
  ///
  /// [url] is the address that was asked, carried along for whoever shows
  /// the technical details, see [VAlbumException.url].
  static VAlbumException failure(
    int status,
    String body,
    String what, {
    String? url,
  }) {
    var info = errorInfoOf(body);
    var message = info == null || info.message.isEmpty ? null : info.message;
    if (message != null) {
      return VAlbumException(
        message,
        status: status,
        url: url,
        reason: message,
        identify: info?.identify,
      );
    }
    return VAlbumException(
      platformMessages.httpFailure(what, status),
      status: status,
      url: url,
    );
  }

  /// The [ErrorInfo] of a refusal's body, `null` if the body is not one.
  static ErrorInfo? errorInfoOf(String body) {
    try {
      var resource = Resource.read(JsonReader.fromString(body));
      return resource is ErrorInfo ? resource : null;
    } catch (_) {
      return null;
    }
  }

  /// The message of an [ErrorInfo] body, `null` if the body is not one.
  static String? errorMessage(String body) {
    try {
      var resource = Resource.read(JsonReader.fromString(body));
      if (resource is ErrorInfo && resource.message.isNotEmpty) {
        return resource.message;
      }
    } catch (_) {
      // Not a resource at all; the status has to do.
    }
    return null;
  }

  /// Releases the underlying HTTP resources.
  void close() => _transport.close();
}

/// A request whose body is counted as the *transport* pulls it.
///
/// The point of issue #59: `http.StreamedRequest` hands the body to an
/// unbounded `StreamController`, so pumping the multipart body into its sink
/// measures how fast the phone reads its own storage, not how fast the bytes
/// leave the device. `IOClient` drains the request body with
/// `addStream(request.finalize())`, so a request that *is* its own body stream
/// is pulled at the pace of the socket: every chunk handed out has been asked
/// for by the transport, and the socket's own buffer is the only slack left.
///
/// Cancellation lives here too: the mapped stream fails as soon as the
/// [UploadHandle] is cancelled, which fails the request rather than quietly
/// truncating a body whose `content-length` promised more.
class _CountingRequest extends http.BaseRequest {
  /// The body, not yet pulled.
  final http.ByteStream _body;

  /// Told the running number of bytes the transport has pulled.
  final void Function(int transferred) _onTransferred;

  /// Watched before every chunk, `null` for an upload that cannot be
  /// cancelled.
  final UploadHandle? _handle;

  _CountingRequest(
    super.method,
    super.url,
    this._body, {
    required void Function(int transferred) onTransferred,
    UploadHandle? handle,
  })  : _onTransferred = onTransferred,
        _handle = handle;

  @override
  http.ByteStream finalize() {
    super.finalize();
    var transferred = 0;
    return http.ByteStream(
      _body.map((chunk) {
        var handle = _handle;
        if (handle != null && handle.cancelled) {
          throw const _UploadCancelled();
        }
        transferred += chunk.length;
        _onTransferred(transferred);
        return chunk;
      }),
    );
  }
}

/// Thrown into the body stream of a cancelled upload, see [_CountingRequest].
///
/// It never reaches a caller: the transport turns it into a failure of the
/// request, and [VAlbumClient.uploadFiles] answers the cancellation with
/// [uploadCancelledMessage].
class _UploadCancelled implements Exception {
  const _UploadCancelled();

  @override
  String toString() => uploadCancelledMessage(platformMessages);
}

/// The header a request names the app's language in, see [appAcceptLanguage].
const String acceptLanguageHeader = "Accept-Language";

/// The one place every request of a [VAlbumClient] passes through.
///
/// `http.Client.get`, `post`, `put` and the streamed upload all end in
/// [http.BaseClient.send], so a decorator around the transport sees every
/// request the app makes — which is what two rules of issue #57 and issue #58
/// need to hold *generally*:
///
///  * an answer, whatever its status, means the server was reached, so the
///    offline state is cleared; only a transport failure leaves it alone (and
///    the load that fell back on a cached copy sets it, see
///    [VAlbumClient._cachedResource]);
///  * every request that *fails* is written into the [DiagnosticsLog] — a
///    transport failure with its *complete* text, a status of 400 or more
///    with its type, its length and the sentence of its `ErrorInfo`; what
///    went well is not written down at all (issue #184).
///
/// The alternative — touching both rules into each of the twenty-odd request
/// methods — is what let the lock-out of issue #57 exist in the first place:
/// [VAlbumClient.loadResource] was the only method that reported having
/// reached the server, and it reported it only for a `200`.
///
/// Nothing secret passes: no request body is ever logged, of an answer only
/// the sentence of its `ErrorInfo`, and of the `Authorization` header only
/// whether there was one.
class _ObservedTransport extends http.BaseClient {
  final http.Client _inner;
  final OfflineState? offlineState;
  final DiagnosticsLog? log;

  _ObservedTransport(this._inner, {this.offlineState, this.log});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Every request says which language the app speaks, so that the server
    // names places in it (issue #234); a caller's own header wins.
    request.headers.putIfAbsent(acceptLanguageHeader, () => appAcceptLanguage);
    var bearer = request.headers.containsKey("Authorization");
    var method = request.method;
    var url = request.url.toString();
    http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error) {
      log?.failed(method, url, error: error, bearer: bearer);
      rethrow;
    }
    // The server spoke; whether it liked the request is the caller's business.
    offlineState?.online();
    var sink = log;
    if (sink == null || response.statusCode < 400) {
      // Nothing that went well is written down (issue #184).
      return response;
    }
    // A refusal is written with what the server said, so its body is read
    // here — an `ErrorInfo` of a few dozen bytes — and handed on unchanged.
    List<int> body;
    try {
      body = await response.stream.toBytes();
    } catch (error) {
      sink.failed(method, url, error: error, bearer: bearer);
      rethrow;
    }
    sink.refused(
      method,
      url,
      status: response.statusCode,
      reason: response.reasonPhrase,
      contentType: response.headers["content-type"],
      contentLength: response.contentLength ?? body.length,
      message: VAlbumClient.errorMessage(
        utf8.decode(body, allowMalformed: true),
      ),
      bearer: bearer,
    );
    return http.StreamedResponse(
      http.ByteStream.fromBytes(body),
      response.statusCode,
      contentLength: body.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// Makes the [VAlbumClient] available to the widget tree.
class VAlbumScope extends InheritedWidget {
  final VAlbumClient client;

  const VAlbumScope({super.key, required this.client, required super.child});

  /// The client provided by the closest enclosing [VAlbumScope].
  static VAlbumClient of(BuildContext context) {
    var scope = context.dependOnInheritedWidgetOfExactType<VAlbumScope>();
    assert(scope != null, "No VAlbumScope found in the widget tree.");
    return scope!.client;
  }

  @override
  bool updateShouldNotify(VAlbumScope oldWidget) => client != oldWidget.client;
}
