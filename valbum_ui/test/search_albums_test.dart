/// The albums a text search finds, above its photos (issue #332): the row
/// "Albums" asked of the folder search beside the photos, shown with the
/// listing's own folder tiles and opened by a tap; absent inside one album,
/// for an excluded text, and where the folder search fails or refuses; a
/// result of its own for the sentence of an empty search; a stale answer
/// ignored; the slider of the AI search pinned above it; hidden by the
/// select mode with the criteria.
library;

import 'dart:async';

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/page_app_bar.dart' show WayBackButton;
import 'package:valbum_ui/search_view.dart' show cutDelay;

import 'search_similarity_cut_test.dart' show CutSpace, scored;
import 'search_view_test.dart'
    show Space, chooseAnne, dataUrl, json, pumpRoute, settle;
import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';

/// The folder search's answer: the album "trip".
const String tripAlbum = '{"folders":[{"path":"2020 Trip","folder":'
    '{"name":"2020 Trip","title":"trip","kind":"ALBUM"}}],"more":false}';

/// The folder search's answer with pictures: the album "trip", its cover
/// as the listing shows it.
const String tripAlbumWithPicture = '{"folders":[{"path":"2020 Trip","folder":'
    '{"name":"2020 Trip","title":"trip","kind":"ALBUM",'
    '"indexPicture":{"image":"x.jpg","scale":1.0}}}],"more":false}';

/// The folder search's answer: the folder "2021".
const String folder2021Match = '{"folders":[{"path":"2021","folder":'
    '{"name":"2021","title":"2021","kind":"FOLDER"}}],"more":false}';

/// The listing of the folder "2021": empty.
const String folder2021 = '["ListingInfo",{"path":"2021","title":"2021",'
    '"folders":[]}]';

const String noAlbums = '{"folders":[],"more":false}';

/// A search that finds no photo.
const String noPhotos = '["AlbumInfo",{"kind":"SEARCH","parts":[]}]';

/// A space whose folder search answers [folders] per text, or fails with
/// [folderStatus]; the answer to a text may be held back.
mixin AlbumAnswers on Space {
  /// The folder search's answer by the text asked; anything else finds none.
  Map<String, String> folders = {"trip": tripAlbum};

  /// The status the folder search fails with, `null` for an answer.
  int? folderStatus;

  /// Holds the folder search's answer to a text back until it completes.
  final Map<String, Completer<void>> holds = {};

  List<http.Request> get folderRequests => [
        for (var request in requests)
          if (request.url.queryParameters["type"] == "folders") request,
      ];

  http.Response? folderAnswer(http.Request request) {
    var parameters = request.url.queryParameters;
    if (parameters["type"] != "folders") {
      return null;
    }
    var status = folderStatus;
    if (status != null) {
      return http.Response("Only for members.", status);
    }
    return json(folders[parameters["q"]] ?? noAlbums);
  }

  VAlbumClient heldClient(http.Response Function(http.Request) answer) =>
      VAlbumClient(
        dataUrl: dataUrl,
        httpClient: MockClient((request) async {
          requests.add(request);
          if (isThumbnailRequest(request)) {
            return http.Response.bytes(transparentPixelPng, 200,
                headers: {"content-type": "image/png"});
          }
          var held = holds[request.url.queryParameters["q"]];
          if (held != null &&
              request.url.queryParameters["type"] == "folders") {
            await held.future;
          }
          return answer(request);
        }),
      );
}

class AlbumSpace extends Space with AlbumAnswers {
  @override
  http.Response answer(http.Request request) {
    if (request.url.queryParameters["type"] == null &&
        Uri.decodeFull(request.url.path) == "/valbum/data/2021/") {
      return json(folder2021);
    }
    return folderAnswer(request) ?? super.answer(request);
  }

  @override
  VAlbumClient get client => heldClient(answer);
}

class AlbumCutSpace extends CutSpace with AlbumAnswers {
  @override
  http.Response answer(http.Request request) =>
      folderAnswer(request) ?? super.answer(request);
}

/// A screen tall enough for the criteria, the albums and the photos.
void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Types [text] into the field and searches for it.
Future<void> type(WidgetTester tester, String text) async {
  await tester.showKeyboard(find.byKey(const Key("search-text")));
  await tester.enterText(find.byKey(const Key("search-text")), text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await settle(tester);
}

Finder get albumRow => find.byKey(const Key("search-albums"));

Finder get tripTile =>
    find.byKey(const ValueKey(("search-album", "2020 Trip")));

void main() {
  testWidgets('typing a text shows the albums above the photos',
      (tester) async {
    tall(tester);
    var space = AlbumSpace();
    await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");

    expect(albumRow, findsOneWidget);
    expect(find.text(testL10n.searchAlbumsHeading), findsOneWidget);
    expect(tripTile, findsOneWidget);
    expect(find.descendant(of: tripTile, matching: find.text("trip")),
        findsOneWidget);
    expect(find.descendant(of: albumRow, matching: find.byType(FolderTile)),
        findsOneWidget,
        reason: "The listing's own tile.");
    // The result line is the photos' heading (issue #333): no heading
    // "Photos" of its own.
    var line = find.byKey(const Key("search-result-line"));
    expect(line, findsOneWidget);
    expect(find.byKey(const Key("search-photos")), findsNothing);
    expect(find.text(testL10n.labelFilterHeading), findsNothing);
    expect(find.byKey(const ValueKey("2020 Trip/x.jpg")), findsOneWidget,
        reason: "The photos the server found, below.");
    expect(
      tester.getTopLeft(find.byKey(const Key("search-albums-heading"))).dy,
      lessThan(tester.getTopLeft(line).dy),
    );
    expect(
      tester.getBottomLeft(line).dy,
      lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const ValueKey("2020 Trip/x.jpg"))).dy),
    );

    var asked = space.folderRequests.single.url;
    expect(asked.path, "/valbum/data/");
    expect(asked.queryParameters["q"], "trip");
    expect(asked.queryParameters["limit"], "200",
        reason: "All of them, as the server answers at most.");
  });

  testWidgets('a tap opens the album, and the way back finds the search',
      (tester) async {
    tall(tester);
    var space = AlbumSpace();
    var delegate = await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");
    var search = delegate.currentConfiguration;
    expect(search, isA<SearchRoute>());

    await tester.tap(tripTile);
    await settle(tester);
    expect(delegate.currentConfiguration,
        const ListingOrAlbumRoute(["2020 Trip"], searchedFrom: []));
    expect(delegate.currentConfiguration.path, "/.search/2020%20Trip/",
        reason: "A reload shows the album with the same way back.");

    // The browser's back button: the location of the search as it was.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec.encodeMethodCall(MethodCall(
        "pushRouteInformation",
        {"location": routeToUri(search).toString(), "state": null},
      )),
      (_) {},
    );
    await settle(tester);
    expect(delegate.currentConfiguration, search);
    expect(
        tester
            .widget<TextField>(find.byKey(const Key("search-text")))
            .controller!
            .text,
        "trip");
    expect(tripTile, findsOneWidget);
  });

  testWidgets('a search inside one album shows no albums', (tester) async {
    tall(tester);
    var space = AlbumSpace();
    await pumpRoute(tester, space, const SearchRoute(["2020 Trip"]));
    await type(tester, "trip");

    expect(find.byKey(const ValueKey("2020 Trip/x.jpg")), findsOneWidget);
    expect(albumRow, findsNothing);
    expect(space.folderRequests, isEmpty);
  });

  testWidgets('an excluded text shows no albums', (tester) async {
    tall(tester);
    var space = AlbumSpace();
    await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");
    expect(albumRow, findsOneWidget);
    var asked = space.folderRequests.length;

    await tester.tap(find.byKey(const Key("search-text-exclude")));
    await settle(tester);
    expect(
        find.byKey(const Key("search-text-exclude-excluded")), findsOneWidget);
    expect(albumRow, findsNothing);
    expect(find.byKey(const Key("search-photos")), findsNothing);
    expect(space.folderRequests.length, asked);
  });

  testWidgets('albums but no photos: the albums, and no sentence',
      (tester) async {
    var space = AlbumSpace()..searchAnswer = noPhotos;
    await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");

    expect(tripTile, findsOneWidget);
    expect(find.byKey(const Key("search-empty")), findsNothing);
    expect(find.byKey(const Key("search-photos")), findsNothing,
        reason: "No heading over no photos.");
  });

  testWidgets('neither albums nor photos: the sentence', (tester) async {
    var space = AlbumSpace()..searchAnswer = noPhotos;
    await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "lake");

    expect(albumRow, findsNothing);
    expect(find.byKey(const Key("search-empty")), findsOneWidget);
  });

  for (var status in const [403, 500]) {
    testWidgets('a folder search answering $status leaves the photos alone',
        (tester) async {
      var space = AlbumSpace()..folderStatus = status;
      await pumpRoute(tester, space, const SearchRoute([]));
      await type(tester, "trip");

      expect(space.folderRequests, isNotEmpty);
      expect(albumRow, findsNothing);
      expect(find.byKey(const ValueKey("2020 Trip/x.jpg")), findsOneWidget);
      expect(find.byKey(const Key("search-photos")), findsNothing);
      expect(find.byKey(const Key("search-error")), findsNothing);
      expect(find.textContaining("Only for members"), findsNothing,
          reason: "Silently.");
    });
  }

  testWidgets('an answer to an earlier text is ignored', (tester) async {
    tall(tester);
    var space = AlbumSpace();
    var held = Completer<void>();
    space.holds["trip"] = held;
    await pumpRoute(tester, space, const SearchRoute([]));
    await tester.enterText(find.byKey(const Key("search-text")), "trip");
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await type(tester, "lake");

    held.complete();
    await settle(tester);
    expect(albumRow, findsNothing,
        reason: "The albums of 'trip' arrived after 'lake' was asked.");
    expect(find.byKey(const ValueKey("2020 Trip/x.jpg")), findsOneWidget);
  });

  testWidgets('another criterion beside the same text asks no albums again',
      (tester) async {
    tall(tester);
    var space = AlbumSpace();
    await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");
    await chooseAnne(tester);

    expect(space.posts("search").length, 2);
    expect(space.folderRequests.length, 1);
    expect(tripTile, findsOneWidget);
  });

  testWidgets('the slider of an AI search stays pinned above the albums',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var space = AlbumCutSpace()
      ..searchAnswer = scored
      ..folders = {"sea": tripAlbum.replaceAll('"trip"', '"sea"')};
    await pumpRoute(tester, space, const SearchRoute([]));
    await tester.enterText(find.byKey(const Key("search-text")), "sea");
    await tester.tap(find.byKey(const Key("search-by-content")));
    await settle(tester);
    expect(albumRow, findsOneWidget, reason: "The AI search's text as well.");
    await tester.tap(find.byKey(const Key("search-similarity")));
    await settle(tester);

    var sliderKey = find.byKey(const Key("search-similarity-slider"));
    var panel = find.byKey(const Key("search-similarity-panel"));
    var before = tester.state(sliderKey);
    var drag = await tester.startGesture(tester.getCenter(sliderKey));
    await tester.pump();
    await drag.moveBy(const Offset(60, 0));
    await tester.pump(cutDelay);
    await settle(tester);
    expect(tester.state(sliderKey), same(before),
        reason: "The slider held is never replaced by the answer.");
    expect(albumRow, findsOneWidget);
    expect(find.descendant(of: find.byType(CustomScrollView), matching: panel),
        findsNothing,
        reason: "Above the results and the albums, never scrolling with them.");
    expect(
        tester.getTopLeft(panel).dy, lessThan(tester.getTopLeft(albumRow).dy));
    await drag.up();
    await settle(tester);
  });

  testWidgets('the select mode hides the albums with the criteria',
      (tester) async {
    tall(tester);
    var space = AlbumSpace()
      ..searchAnswer = '["AlbumInfo",{"kind":"SEARCH","parts":['
          '["ImagePart",{"kind":"IMAGE","name":"2020 Trip/x.jpg",'
          '"date":1015113600000,"width":2048,"height":1536,'
          '"orientation":"IDENTITY","ref":{"hash":"","path":"2020 Trip/x.jpg"}}]],'
          '"rights":[{"name":"view"},{"name":"download"}]}]';
    await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");
    expect(albumRow, findsOneWidget);

    await withFakeImageHttp(
        () => tester.longPress(find.byKey(const ValueKey("2020 Trip/x.jpg"))));
    await settle(tester);
    expect(find.byKey(const Key("select-mode-count")), findsOneWidget);
    expect(find.byKey(const Key("search-criteria")), findsNothing);
    expect(albumRow, findsNothing);
    expect(find.byKey(const Key("search-photos")), findsNothing);
  });

  group('the way back from an album found (issue #332)', () {
    Future<VAlbumRouterDelegate> openTrip(WidgetTester tester) async {
      tall(tester);
      var delegate =
          await pumpRoute(tester, AlbumSpace(), const SearchRoute([]));
      await type(tester, "trip");
      await tester.tap(tripTile);
      await settle(tester);
      expect(delegate.currentConfiguration,
          const ListingOrAlbumRoute(["2020 Trip"], searchedFrom: []));
      return delegate;
    }

    void expectSearchAsLeft(
        WidgetTester tester, VAlbumRouterDelegate delegate) {
      expect(delegate.currentConfiguration, isA<SearchRoute>());
      expect(
          tester
              .widget<TextField>(find.byKey(const Key("search-text")))
              .controller!
              .text,
          "trip");
      expect(tripTile, findsOneWidget, reason: "The albums still there.");
      expect(find.byKey(const ValueKey("2020 Trip/x.jpg")), findsOneWidget);
    }

    testWidgets('the album\'s back arrow', (tester) async {
      var delegate = await openTrip(tester);
      await tester.tap(find.byType(WayBackButton).last);
      await settle(tester);
      expectSearchAsLeft(tester, delegate);
    });

    testWidgets('Escape', (tester) async {
      var delegate = await openTrip(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expectSearchAsLeft(tester, delegate);
    });

    testWidgets('the system\'s back', (tester) async {
      var delegate = await openTrip(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expectSearchAsLeft(tester, delegate);
    });

    testWidgets('a photo of the album closed, then the back arrow',
        (tester) async {
      var delegate = await openTrip(tester);
      delegate.go(const ImageRoute(["2020 Trip"], "x.jpg"));
      await settle(tester);
      delegate.goUp();
      await settle(tester);
      expect(delegate.currentConfiguration,
          const ListingOrAlbumRoute(["2020 Trip"], searchedFrom: []),
          reason: "Still the album the search opened.");
      await tester.tap(find.byType(WayBackButton).last);
      await settle(tester);
      expectSearchAsLeft(tester, delegate);
    });

    testWidgets('a folder found: its back arrow leads to the search',
        (tester) async {
      tall(tester);
      var space = AlbumSpace()..folders = {"2021": folder2021Match};
      var delegate = await pumpRoute(tester, space, const SearchRoute([]));
      await type(tester, "2021");
      await tester.tap(find.byKey(const ValueKey(("search-album", "2021"))));
      await settle(tester);
      expect(delegate.currentConfiguration,
          const ListingOrAlbumRoute(["2021"], searchedFrom: []));
      expect(delegate.currentConfiguration.path, "/.search/2021/");
      await tester.tap(find.byType(WayBackButton).last);
      await settle(tester);
      expect(delegate.currentConfiguration, isA<SearchRoute>());
      expect(
          find.byKey(const ValueKey(("search-album", "2021"))), findsOneWidget);
    });

    testWidgets('the same album opened by the listing goes up as ever',
        (tester) async {
      tall(tester);
      var delegate =
          await pumpRoute(tester, AlbumSpace(), const ListingOrAlbumRoute([]));
      await tester.tap(find.text("2020 Trip").first);
      await settle(tester);
      expect(delegate.currentConfiguration,
          const ListingOrAlbumRoute(["2020 Trip"]));
      await tester.tap(find.byType(WayBackButton).last);
      await settle(tester);
      expect(delegate.currentConfiguration, ListingOrAlbumRoute.root);
    });
  });

  group('the pictures of the albums found', () {
    List<String> thumbnailUrls(WidgetTester tester) => [
          for (var image in tester.widgetList<Image>(
              find.descendant(of: albumRow, matching: find.byType(Image))))
            if (image.image is ThumbnailImage)
              (image.image as ThumbnailImage).url,
        ];

    testWidgets('are asked for and shown as the listing shows them',
        (tester) async {
      tall(tester);
      var space = AlbumSpace()..folders = {"trip": tripAlbumWithPicture};
      await pumpRoute(tester, space, const SearchRoute([]));
      await withFakeImageHttp(() => type(tester, "trip"));

      expect(
          space.folderRequests.single.url.queryParameters["pictures"], "true");
      expect(thumbnailUrls(tester), ["$dataUrl/2020 Trip/x.jpg?type=tn"]);
      expect(find.descendant(of: tripTile, matching: find.byIcon(Icons.folder)),
          findsNothing);
    });

    testWidgets('an answer without them shows the folder icon', (tester) async {
      tall(tester);
      await pumpRoute(tester, AlbumSpace(), const SearchRoute([]));
      await type(tester, "trip");

      expect(thumbnailUrls(tester), isEmpty);
      expect(find.descendant(of: tripTile, matching: find.byIcon(Icons.folder)),
          findsOneWidget);
    });
  });
}
