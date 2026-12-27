/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.AuthMode;
import de.haumacher.imageServer.auth.AuthService;
import de.haumacher.imageServer.auth.InviteMode;
import de.haumacher.imageServer.auth.Privacy;
import de.haumacher.imageServer.auth.Ratings;
import de.haumacher.imageServer.auth.ShareStore;
import de.haumacher.imageServer.auth.SpaceMode;
import de.haumacher.imageServer.auth.Spaces;
import de.haumacher.imageServer.shared.model.ErrorInfo;
import de.haumacher.imageServer.shared.model.Orientation;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.ui.Settings;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import de.haumacher.util.servlet.ResourceServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.awt.image.BufferedImage;
import java.io.File;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Stream;
import javax.imageio.ImageIO;
import junit.framework.TestCase;

/**
 * Test case for issue #104: a share link posted in a messenger shows a card.
 *
 * <p>
 * The front door is driven headlessly, exactly as {@link TestInvitationRedirect} drives it: the
 * real {@link ResourceServlet} with the {@link SharePreview} the server wires into it, and the real
 * {@link ImageServlet} of the space beside it, so that a crawler is answered the way a crawler is
 * answered.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
@SuppressWarnings("javadoc")
public class TestSharePreview extends TestCase {

	/** An album whose stored index picture is one a members' link may show. */
	private static final String ZOO = "Zoo";

	/** An album whose stored index picture is private. */
	private static final String TRIP = "Trip";

	/** An album that holds nothing but a private photo. */
	private static final String VAULT = "Vault";

	/** A folder of albums. */
	private static final String HOLIDAYS = "Holidays";

	/** A title that has to be escaped before it may stand in an attribute. */
	private static final String AWKWARD = "Alice & <Bob> \"2024\"";

	/** The day the {@link #TRIP} album is dated, see the sidecar below. */
	private static final long TRIP_DATE = 1714514400000L;

	/** The day the newest album of {@link #HOLIDAYS} is dated. */
	private static final long ALPS_DATE = 1717192800000L;

	private Path _base;

	private Path _webRoot;

	private Spaces _spaces;

	private ResourceServlet _app;

	private final Map<String, ImageServlet> _data = new HashMap<>();

	private SpaceServlet _front;

	/** The configured public address, see issue #199; <code>null</code> for none. */
	private String _publicUrl;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_base = Files.createTempDirectory("valbum-share-preview");
		_webRoot = Files.createTempDirectory("valbum-share-preview-web");
		Files.write(_webRoot.resolve("index.html"),
			("<html><head><base href=\"/\"><title>valbum_ui</title></head><body>app</body></html>")
				.getBytes(StandardCharsets.UTF_8));
		Files.write(_webRoot.resolve("main.dart.js"), "// app".getBytes(StandardCharsets.UTF_8));
	}

	@Override
	protected void tearDown() throws Exception {
		if (_front != null) {
			_front.destroy();
			_front = null;
		} else {
			for (ImageServlet servlet : _data.values()) {
				servlet.destroy();
			}
			if (_app != null) {
				_app.destroy();
			}
		}
		_data.clear();
		_app = null;
		_spaces = null;
		delete(_base);
		delete(_webRoot);
		super.tearDown();
	}

	// --- The tags. ---

	/** What a messenger reads when the link of an album is fetched. */
	public void testThePageOfAShareBaseCarriesTheCard() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse page = get("/s/" + token + "/");
		assertEquals(HttpServletResponse.SC_OK, page.status());
		String html = page.body();
		assertTrue("The base is rewritten exactly as before: " + html,
			html.contains("<base href=\"/valbum/s/" + token + "/\">"));
		assertTrue(html, html.contains("<title>Zoo</title>"));
		assertFalse("The application's own title says nothing about the album: " + html,
			html.contains("valbum_ui"));
		assertTrue(html, html.contains("<meta property=\"og:title\" content=\"Zoo\">"));
		assertTrue(html, html.contains("<meta property=\"og:description\" content=\"A day out\">"));
		assertTrue(html, html.contains(
			"<meta property=\"og:url\" content=\"http://example.org/valbum/s/" + token + "/\">"));
		assertTrue(html, html.contains("<meta property=\"og:image\" content=\"http://example.org/valbum/s/"
			+ token + "/cover.jpg\">"));
		assertTrue(html, html.contains("<meta name=\"twitter:card\" content=\"summary_large_image\">"));
	}

	/** The label is the maker's memento (issue #97); the card names the album. */
	public void testTheCardNamesTheAlbumAndNotTheLabel() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN, "For the grandparents");

		String html = body(get("/s/" + token + "/"));
		assertTrue(html, html.contains("<meta property=\"og:title\" content=\"Zoo\">"));
		assertFalse("The label never leaves the place where links are managed: " + html,
			html.contains("grandparents"));
	}

	/** A page that carries no title of its own keeps the one the card gives it. */
	public void testAPageWithoutATitleGetsOne() throws Exception {
		Files.write(_webRoot.resolve("index.html"),
			"<html><head><base href=\"/\"></head><body>app</body></html>".getBytes(StandardCharsets.UTF_8));
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/s/" + token + "/"));
		assertTrue(html, html.contains("<title>Zoo</title>"));
	}

	/** A title carrying markup is escaped before it stands in an attribute. */
	public void testAnAwkwardTitleIsEscaped() throws Exception {
		single();
		String token = share("", HOLIDAYS, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/s/" + token + "/"));
		assertTrue(html, html.contains(
			"<meta property=\"og:title\" content=\"Alice &amp; &lt;Bob&gt; &quot;2024&quot;\">"));
		assertFalse("Nothing of the title is left unescaped: " + html, html.contains("<Bob>"));
	}

	/** An album without a subtitle is announced by the day it happened. */
	public void testAnAlbumWithoutASubtitleIsDescribedByItsDate() throws Exception {
		single();
		String token = share("", TRIP, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/s/" + token + "/"));
		String day = java.time.format.DateTimeFormatter.ISO_LOCAL_DATE.format(
			java.time.Instant.ofEpochMilli(TRIP_DATE).atZone(java.time.ZoneId.systemDefault()).toLocalDate());
		assertTrue("Expected the album's own date: " + html,
			html.contains("<meta property=\"og:description\" content=\"" + day + "\">"));
	}

	/** An invitation is private: it gets no card. */
	public void testAnInvitationBaseIsUntouched() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/i/" + token + "/"));
		assertFalse("An invitation never says what it opens: " + html, html.contains("og:"));
		assertTrue(html, html.contains("<base href=\"/valbum/i/" + token + "/\">"));
		assertTrue("The page is the one it always was: " + html, html.contains("valbum_ui"));
	}

	/** The context root is no session: the ordinary start page is untouched. */
	public void testTheOrdinaryStartPageIsUntouched() throws Exception {
		single();
		share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/"));
		assertFalse(html, html.contains("og:"));
		assertTrue(html, html.contains("valbum_ui"));
	}

	/** A link nobody issued opens nothing and says nothing; the page is the one it was. */
	public void testAnUnknownTokenGetsNoCard() throws Exception {
		single();

		String html = body(get("/s/nobody-issued-this/"));
		assertFalse(html, html.contains("og:"));
		assertTrue(html, html.contains("<base href=\"/valbum/s/nobody-issued-this/\">"));
	}

	// --- The cover. ---

	/** The cover is answered without any bearer: the token in the path is the authority. */
	public void testTheCoverIsServedAnonymously() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertEquals("image/jpeg", cover.contentType());
		assertEquals("no-store", cover.header("Cache-Control"));
		assertEquals("Authorization", cover.header("Vary"));
		assertTrue("Expected the preview of the album's index picture.",
			Arrays.equals(preview(ZOO, "members.jpg"), cover.bodyBytes()));
	}

	/**
	 * The card of a collection (issue #221) is drawn with the photograph its picture stands for,
	 * read from the album it lies in, as the link sees it there: a private one is never the card.
	 */
	public void testTheCoverOfACollectionIsItsPhotographAsTheLinkSeesIt() throws Exception {
		single();
		String zoo = de.haumacher.imageServer.upload.HashCache.sha256(_base.resolve(ZOO).resolve("public.jpg").toFile());
		String trip = de.haumacher.imageServer.upload.HashCache.sha256(_base.resolve(TRIP).resolve("private.jpg").toFile());
		album(_base, "Picks", "[\"AlbumInfo\",{\"kind\":\"COLLECTION\",\"title\":\"Picks\","
			+ "\"indexPicture\":{\"image\":\"secret.jpg\"},\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"secret.jpg\",\"ref\":{\"hash\":\"" + trip + "\",\"path\":\"" + TRIP
			+ "/private.jpg\"}}],"
			+ "[\"ImagePart\",{\"name\":\"open.jpg\",\"ref\":{\"hash\":\"" + zoo + "\",\"path\":\"" + ZOO
			+ "/public.jpg\"}}]]}]");
		// What the albums hold is known by its hash once the space is indexed, see issue #118.
		_data.get("").index().indexNow();
		String token = share("", "Picks", Privacy.MEMBERS, Ratings.MIN);

		assertTrue(get("/s/" + token + "/").body().contains("<title>Picks</title>"));
		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("The first photograph the link may see.", Arrays.equals(preview(ZOO, "public.jpg"), cover.bodyBytes()));
	}

	/**
	 * The card of a saved search is drawn with the picture stored for it, as its tile is (issue
	 * #287), and the search is not run for it: a run would pick a match of the moment. Where the
	 * link may not see the stored picture, the card has none — never another match.
	 */
	public void testTheCoverOfASavedSearchIsItsStoredPicture() throws Exception {
		single();
		String search = "[\"AlbumInfo\",{\"kind\":\"SEARCH\",\"title\":\"Zoo pick\","
			+ "\"indexPicture\":{\"image\":\"" + ZOO + "/members.jpg\"},"
			+ "\"query\":{\"version\":1,\"root\":[\"SearchFolder\",{\"path\":\"" + ZOO + "\"}]}}]";
		album(_base, "Pick", search);
		_data.get("").index().indexNow();
		long before = _data.get("").searchRuns();

		String members = share("", "Pick", Privacy.MEMBERS, Ratings.MIN);
		assertTrue(get("/s/" + members + "/").body().contains("<title>Zoo pick</title>"));
		FakeResponse cover = get("/s/" + members + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("The stored picture, not the first match.",
			Arrays.equals(preview(ZOO, "members.jpg"), cover.bodyBytes()));

		String everybody = share("", "Pick", Privacy.PUBLIC, Ratings.MIN);
		FakeResponse none = get("/s/" + everybody + "/cover.jpg");
		assertEquals("No other match stands in for the stored picture.", HttpServletResponse.SC_NOT_FOUND,
			none.status());
		assertEquals(SharePreview.COVER_NONE, error(none).getMessage());

		assertEquals("No card ran the search.", before, _data.get("").searchRuns());
	}

	/**
	 * The card of an album whose picture is cropped shows the region, as the album's tile does
	 * (issue #212); a folder's card likewise, through the region its listing entry derives.
	 */
	public void testACroppedCoverIsCut() throws Exception {
		single();
		String crop = ",\"crop\":{\"x\":0.5,\"y\":0.0,\"w\":0.5,\"h\":0.5}";
		Path zoo = _base.resolve(ZOO).resolve("index.json");
		Files.write(zoo, new String(Files.readAllBytes(zoo), StandardCharsets.UTF_8)
			.replace("\"privacy\":1}", "\"privacy\":1" + crop + "}").getBytes(StandardCharsets.UTF_8));
		Path alps = _base.resolve(HOLIDAYS).resolve("Alps").resolve("index.json");
		Files.write(alps, new String(Files.readAllBytes(alps), StandardCharsets.UTF_8)
			.replace("\"height\":3}", "\"height\":3" + crop + "}").getBytes(StandardCharsets.UTF_8));
		double[] region = { 0.5, 0, 0.5, 0.5 };

		FakeResponse cover = get("/s/" + share("", ZOO, Privacy.MEMBERS, Ratings.MIN) + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("Expected the cut preview of the album's index picture.", Arrays.equals(
			Files.readAllBytes(PreviewCache.createPreview(_base.resolve(ZOO).resolve("members.jpg").toFile(), region)
				.toPath()),
			cover.bodyBytes()));

		FakeResponse folder = get("/s/" + share("", HOLIDAYS, Privacy.MEMBERS, Ratings.MIN) + "/cover.jpg");
		assertEquals(folder.body(), HttpServletResponse.SC_OK, folder.status());
		assertTrue("Expected the cut preview of the folder's first child.", Arrays.equals(
			Files.readAllBytes(PreviewCache.createPreview(
				_base.resolve(HOLIDAYS).resolve("Alps").resolve("alps.jpg").toFile(), region).toPath()),
			folder.bodyBytes()));
	}

	/**
	 * A recipient's own link of a personal share (issue #198) carries the card too, and fetching it
	 * &mdash; which is what a messenger does with every link posted &mdash; opens nothing: the
	 * recipient's first open is still theirs.
	 */
	public void testARecipientsOwnLinkCarriesTheCardAndStaysUnopened() throws Exception {
		single();
		de.haumacher.imageServer.auth.ContactStore contacts = auth("").getContacts();
		de.haumacher.imageServer.auth.ContactStore.Contact petra = contacts.enter(contacts.read("", "Tante Petra",
			java.util.Collections.singletonList(new String[] { "email", "petra@gmx.de" })), "admin");
		ShareStore.IssuedPersonal issued = auth("").getShares().createPersonal("admin", ZOO, "", "", Privacy.MEMBERS,
			Ratings.MIN, java.util.Arrays.asList("view"), "admin", java.util.Arrays.asList(petra.getId()));
		String token = issued.getTokens().get(petra.getId());

		String html = body(get("/s/" + token + "/"));
		assertTrue(html, html.contains("<meta property=\"og:title\" content=\"Zoo\">"));
		assertTrue(html, html.contains("/s/" + token + "/cover.jpg"));
		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue(Arrays.equals(preview(ZOO, "members.jpg"), cover.bodyBytes()));
		assertTrue("Neither the page nor the cover opened her link.",
			issued.getIssued().getLink().getRecipients().get(0).getOpened().isEmpty());
		assertTrue(contacts.get(petra.getId()).getSessions().isEmpty());
	}

	/** An index picture the link may not show falls back to the first image it may show. */
	public void testAHiddenIndexPictureFallsBackToTheFirstVisibleImage() throws Exception {
		single();
		String token = share("", TRIP, Privacy.PUBLIC, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("The stored index picture is private; the public photo takes its place.",
			Arrays.equals(preview(TRIP, "public.jpg"), cover.bodyBytes()));
	}

	/**
	 * A link on an album whose <code>index.json</code> cannot be read (issue #254): the page is
	 * served, its card says nothing out of the album, and the link's title is empty, never a 500.
	 */
	public void testALinkOnAnUnreadableAlbumDrawsNoCard() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);
		Path sidecar = _base.resolve(ZOO).resolve("index.json");
		byte[] broken = "[\"AlbumInfo\",{\"title\":\"Zoo\",\"parts\":[".getBytes(StandardCharsets.UTF_8);
		Files.write(sidecar, broken);
		assertTrue(sidecar.toFile().setLastModified(System.currentTimeMillis() + 10_000));

		FakeResponse page = get("/s/" + token + "/");
		assertEquals(page.body(), HttpServletResponse.SC_OK, page.status());
		assertFalse(page.body(), page.body().contains("og:image"));
		assertEquals("", SharePreview.linkTitle(_data.get("").cache(), _base,
			auth("").getShares().lookup(token)));
		assertTrue("Never written.", Arrays.equals(broken, Files.readAllBytes(sidecar)));
	}

	/**
	 * A link an earlier build made on a NAS's <code>@eaDir</code>, which it listed as an album, draws
	 * no card: that folder is no part of the library any more, see issue #173.
	 */
	public void testALinkOnLitterHasNoCover() throws Exception {
		single();
		album(_base, ZOO + "/@eaDir", "[\"AlbumInfo\",{\"title\":\"@eaDir\",\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"SYNOPHOTO_THUMB_M.jpg\",\"width\":4,\"height\":3}]]}]",
			"SYNOPHOTO_THUMB_M.jpg");
		String token = share("", ZOO + "/@eaDir", Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(HttpServletResponse.SC_NOT_FOUND, cover.status());
		String html = body(get("/s/" + token + "/"));
		assertFalse("No picture of DSM's is named: " + html, html.contains("og:image"));
		assertFalse("Nor its title: " + html, html.contains("@eaDir"));
	}

	/** A link that may show nothing has no cover, and its page names none. */
	public void testALinkWithoutAVisibleImageHasNoCover() throws Exception {
		single();
		String token = share("", VAULT, Privacy.PUBLIC, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(HttpServletResponse.SC_NOT_FOUND, cover.status());
		assertEquals(SharePreview.COVER_NONE, error(cover).getMessage());

		String html = body(get("/s/" + token + "/"));
		assertFalse("Nothing to show, nothing to name: " + html, html.contains("og:image"));
		assertTrue("The rest of the card stands: " + html, html.contains("og:title"));
	}

	/** A rating limit hides a photo from the card exactly as it hides it from the album. */
	public void testARatingLimitDecidesTheCover() throws Exception {
		single();
		String token = share("", HOLIDAYS + "/Rejected", Privacy.MEMBERS, 0);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("The rejected photo is the index picture and is hidden.",
			Arrays.equals(preview(HOLIDAYS + "/Rejected", "kept.jpg"), cover.bodyBytes()));
	}

	/**
	 * A photograph in the trash is never a card's cover, not even for a link showing "every
	 * photo", see issue #152.
	 */
	public void testATrashedPhotoIsNeverTheCover() throws Exception {
		single();
		Path sidecar = _base.resolve(HOLIDAYS + "/Rejected").resolve("index.json");
		Files.write(sidecar, new String(Files.readAllBytes(sidecar), StandardCharsets.UTF_8)
			.replace("\"rating\":-1", "\"rating\":-2").getBytes(StandardCharsets.UTF_8));
		String token = share("", HOLIDAYS + "/Rejected", Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("The trashed index picture is the editors' alone.",
			Arrays.equals(preview(HOLIDAYS + "/Rejected", "kept.jpg"), cover.bodyBytes()));
	}

	/**
	 * A link showing one label is drawn with a photograph carrying it, never with the album's index
	 * picture where that one does not, see issue #213.
	 */
	public void testALabelDecidesTheCover() throws Exception {
		single();
		Path sidecar = _base.resolve(ZOO).resolve("index.json");
		Files.write(sidecar, new String(Files.readAllBytes(sidecar), StandardCharsets.UTF_8)
			.replace("{\"name\":\"public.jpg\",", "{\"name\":\"public.jpg\",\"labels\":[{\"name\":\"Day\"}],")
			.getBytes(StandardCharsets.UTF_8));
		ShareStore shares = auth("").getShares();
		ShareStore.Issued issued = shares.create("admin", ZOO, "", "", Privacy.MEMBERS, Ratings.MIN);
		shares.setPhotoLabel(issued.getLink(), "Day");

		FakeResponse cover = get("/s/" + issued.getToken() + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("The index picture carries no label and gives way to the one that does.",
			Arrays.equals(preview(ZOO, "public.jpg"), cover.bodyBytes()));

		ShareStore.Issued none = shares.create("admin", ZOO, "", "", Privacy.MEMBERS, Ratings.MIN);
		shares.setPhotoLabel(none.getLink(), "Night");
		assertEquals("No photograph carries the label: no cover.", HttpServletResponse.SC_NOT_FOUND,
			get("/s/" + none.getToken() + "/cover.jpg").status());
	}

	// --- Turned as the app shows it, see issue #349. ---

	/** The reported case: turned by 180 degrees in the app, upside down on the card. And every other turn. */
	public void testATurnedCoverIsShownAsInTheApp() throws Exception {
		single();
		for (Orientation orientation : Orientation.values()) {
			turnedAlbum("Turned " + orientation, "\"orientation\":\"" + orientation + "\"");
			assertQuadrants(orientation, "Turned " + orientation);
		}
	}

	/** The region is the stored one, the lower right quarter of the picture as shown. */
	public void testATurnedAndCroppedCoverShowsTheStoredRegion() throws Exception {
		single();
		turnedAlbum("Cut", "\"orientation\":\"ROT_L\",\"crop\":{\"x\":0.5,\"y\":0.5,\"w\":0.5,\"h\":0.5}");
		BufferedImage card = card("Cut");
		assertEquals("A quarter of a picture turned upright.", 2.0 / 3, (double) card.getWidth() / card.getHeight(), 0.02);
		// The quarter of the picture that Crops.toShown puts at the lower right.
		java.awt.Color expected = null;
		java.awt.Color[] colors = { TestCrop.RED, TestCrop.GREEN, TestCrop.BLUE, TestCrop.YELLOW };
		for (int n = 0; n < 4; n++) {
			de.haumacher.imageServer.shared.model.Crop at =
				Crops.toShown(Orientation.ROT_L, new double[] { (n % 2) * 0.5, (n / 2) * 0.5, 0.5, 0.5 });
			if (at.getX() > 0.4 && at.getY() > 0.4) {
				expected = colors[n];
			}
		}
		TestCrop.assertColor("The region", expected, card.getRGB(card.getWidth() / 2, card.getHeight() / 2), 40);
	}

	/** A folder of folders: by its first child, and by the child it chose. */
	public void testAFoldersCoverIsTurnedAsItsTile() throws Exception {
		single();
		String cover = "\"indexPicture\":{\"image\":\"q.jpg\",\"orientation\":\"%s\"},";
		turnedAlbum("Folder/2024 First", "\"orientation\":\"ROT_R\"", String.format(cover, "ROT_R"));
		assertQuadrants(Orientation.ROT_R, "Folder");

		turnedAlbum("Folder/2020 Chosen", "\"orientation\":\"ROT_180\"", String.format(cover, "ROT_180"));
		Files.writeString(_base.resolve("Folder/index.json"), "[\"ListingInfo\",{\"index\":\"2020 Chosen\"}]");
		_data.get("").cache().invalidateTree(new PathInfo(_base, java.nio.file.Paths.get("Folder")));
		assertQuadrants(Orientation.ROT_180, "Folder");
	}

	/** A reference is shown as the album it lies in turned it. */
	public void testTheCoverOfACollectionIsTurned() throws Exception {
		single();
		turnedAlbum("Origin", "\"orientation\":\"ROT_L\"");
		String hash = de.haumacher.imageServer.upload.HashCache.sha256(_base.resolve("Origin/q.jpg").toFile());
		album(_base, "Picks", "[\"AlbumInfo\",{\"title\":\"Picks\",\"parts\":[[\"ImagePart\",{\"name\":\"r.jpg\","
			+ "\"ref\":{\"hash\":\"" + hash + "\",\"path\":\"Origin/q.jpg\"}}]]}]");
		_data.get("").index().indexNow();
		assertQuadrants(Orientation.ROT_L, "Picks");
	}

	/** A video's poster is turned too. */
	public void testAPosterIsTurned() throws Exception {
		single();
		Files.createDirectories(_base.resolve("Clip"));
		Files.copy(new File("src/test/fixtures/test-album/2005-08-24 Blumen und Fliegen/MVI_0450.mp4").toPath(),
			_base.resolve("Clip/clip.mp4"));
		Files.writeString(_base.resolve("Clip/index.json"), "[\"AlbumInfo\",{\"title\":\"Clip\",\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"clip.mp4\",\"kind\":\"VIDEO\",\"width\":320,\"height\":240,"
			+ "\"orientation\":\"ROT_R\"}]]}]");
		BufferedImage plain =
			ImageIO.read(PreviewCache.createPreview(_base.resolve("Clip/clip.mp4").toFile()));
		BufferedImage card = card("Clip");
		assertEquals(plain.getHeight(), card.getWidth());
		assertEquals(plain.getWidth(), card.getHeight());
	}

	/** While the background has not made the preview, a turned cover is as pending as any other. */
	public void testATurnedCoverNotMadeYetIsPending() throws Exception {
		single();
		turnedAlbum("Later", "\"orientation\":\"ROT_180\"");
		String token = share("", "Later", Privacy.MEMBERS, Ratings.MIN);
		assertEquals(HttpServletResponse.SC_OK, get("/s/" + token + "/").status());
		_data.get("").cache().setBackground(true);
		assertEquals(HttpServletResponse.SC_ACCEPTED, get("/s/" + token + "/cover.jpg").status());
	}

	/** Turned while answering: nothing beyond the album's own preview is kept. */
	public void testATurnedCoverLeavesNothingBehind() throws Exception {
		single();
		turnedAlbum("Clean", "\"orientation\":\"ROT_L\"");
		File preview = PreviewCache.createPreview(_base.resolve("Clean/q.jpg").toFile());
		byte[] before = Files.readAllBytes(preview.toPath());
		card("Clean");
		String token = share("", "Clean", Privacy.MEMBERS, Ratings.MIN);
		String library = fingerprint(_base);
		List<String> cached = cached("Clean");
		assertEquals(HttpServletResponse.SC_OK, get("/s/" + token + "/cover.jpg").status());
		assertEquals(cached, cached("Clean"));
		assertTrue(Arrays.equals(before, Files.readAllBytes(preview.toPath())));
		assertEquals(library, fingerprint(_base));
	}

	private List<String> cached(String album) throws Exception {
		try (Stream<Path> files = Files.list(_base.resolve(album).resolve(PreviewCache.CACHE_DIRECTORY_NAME))) {
			return files.map(file -> file.getFileName().toString()).filter(name -> name.startsWith("preview-")).sorted()
				.collect(java.util.stream.Collectors.toList());
		}
	}

	private void turnedAlbum(String path, String stored) throws Exception {
		turnedAlbum(path, stored, "");
	}

	/** An album of the one photograph <code>q.jpg</code>, the quadrants of {@link TestCrop}. */
	private void turnedAlbum(String path, String stored, String cover) throws Exception {
		album(_base, path, "[\"AlbumInfo\",{\"title\":\"Turned\"," + cover + "\"parts\":[[\"ImagePart\",{\"name\":\"q.jpg\","
			+ "\"width\":1200,\"height\":800," + stored + "}]]}]");
		TestCrop.quadrants(_base.resolve(path).resolve("q.jpg").toFile(), 1200, 800);
	}

	private void assertQuadrants(Orientation orientation, String path) throws Exception {
		TestCrop.assertTurned(path + " " + orientation, orientation, card(path), 900, 600, 40);
	}

	/** The picture a messenger is answered for a link on the given folder. */
	private BufferedImage card(String path) throws Exception {
		FakeResponse cover = get("/s/" + share("", path, Privacy.MEMBERS, Ratings.MIN) + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertEquals("image/jpeg", cover.contentType());
		return ImageIO.read(new java.io.ByteArrayInputStream(cover.bodyBytes()));
	}

	/** A shared folder is drawn with the picture of its first child that has one. */
	public void testAFolderIsDrawnWithItsFirstChild() throws Exception {
		single();
		String token = share("", HOLIDAYS, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("Expected the cover of the newest album of the folder.",
			Arrays.equals(preview(HOLIDAYS + "/Alps", "alps.jpg"), cover.bodyBytes()));
	}

	/** A shared folder that chose a child is drawn with that child's picture, see issue #110. */
	public void testAFolderIsDrawnWithTheChildItChose() throws Exception {
		single();
		Files.write(_base.resolve(HOLIDAYS).resolve("index.json"),
			("[\"ListingInfo\",{\"title\":\"" + AWKWARD.replace("\"", "\\\"")
				+ "\",\"index\":\"Rejected\"}]").getBytes(StandardCharsets.UTF_8));
		String token = share("", HOLIDAYS, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("Expected the picture of the chosen album, not the newest one.",
			Arrays.equals(preview(HOLIDAYS + "/Rejected", "rejected.jpg"), cover.bodyBytes()));
	}

	/** A deleted link is unknown at the cover, too, and its page carries no card (#217). */
	public void testADeletedLinkIsGone() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);
		assertEquals(HttpServletResponse.SC_OK, get("/s/" + token + "/cover.jpg").status());

		auth("").deleteLink(auth("").getShares().lookup(token).getId());

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(HttpServletResponse.SC_GONE, cover.status());
		assertEquals("As if it had never been made.", SharePreview.COVER_UNKNOWN, error(cover).getMessage());

		FakeResponse page = get("/s/" + token + "/");
		assertEquals("The page still serves; the application says what became of the link.",
			HttpServletResponse.SC_OK, page.status());
		assertFalse(page.body(), page.body().contains("og:"));
	}

	/** An expired link is gone at the cover, too. */
	public void testAnExpiredLinkIsGone() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN, "",
			java.time.Instant.now().minusSeconds(60).toString());

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(HttpServletResponse.SC_GONE, cover.status());
		assertEquals(AuthService.LINK_EXPIRED, error(cover).getMessage());
		assertFalse(body(get("/s/" + token + "/")).contains("og:"));
	}

	/** A token nobody issued opens no cover either. */
	public void testAnUnknownTokenHasNoCover() throws Exception {
		single();

		FakeResponse cover = get("/s/nobody-issued-this/cover.jpg");
		assertEquals(HttpServletResponse.SC_GONE, cover.status());
		assertEquals(SharePreview.COVER_UNKNOWN, error(cover).getMessage());
	}

	/** Below an invitation base the name is no cover but a route of the application. */
	public void testAnInvitationHasNoCover() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse response = get("/i/" + token + "/cover.jpg");
		assertEquals(HttpServletResponse.SC_OK, response.status());
		assertTrue("An invitation serves no cover; the name is a route of the application: "
			+ response.body(), response.body().contains("valbum_ui"));
	}

	/** The application's own files below a share base are served as they always were. */
	public void testAnAssetBelowAShareBaseIsServed() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse asset = get("/s/" + token + "/main.dart.js");
		assertEquals(HttpServletResponse.SC_OK, asset.status());
		assertEquals("// app", asset.body());
	}

	// --- A multi-space server. ---

	/** The card and the cover of a space's link are spelled under that space. */
	public void testASpaceSpellsItsOwnCardAndCover() throws Exception {
		multi("alice", "bob");
		String token = share("alice", ZOO, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/alice/s/" + token + "/"));
		assertTrue(html, html.contains("<base href=\"/valbum/alice/s/" + token + "/\">"));
		assertTrue(html, html.contains(
			"<meta property=\"og:url\" content=\"http://example.org/valbum/alice/s/" + token + "/\">"));
		assertTrue(html, html.contains("<meta property=\"og:image\" content=\"http://example.org/valbum/alice/s/"
			+ token + "/cover.jpg\">"));

		FakeResponse cover = get("/alice/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertEquals("image/jpeg", cover.contentType());
	}

	/** A space knows only its own links: another space's token opens nothing there. */
	public void testATokenOfAnotherSpaceIsUnknown() throws Exception {
		multi("alice", "bob");
		String token = share("alice", ZOO, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/bob/s/" + token + "/cover.jpg");
		assertEquals(HttpServletResponse.SC_GONE, cover.status());
		assertEquals(SharePreview.COVER_UNKNOWN, error(cover).getMessage());
		assertFalse(body(get("/bob/s/" + token + "/")).contains("og:"));
	}

	// --- The configured public address (issue #199). ---

	/**
	 * Where <code>VALBUM_PUBLIC_URL</code> says where the album is reached from outside, the card
	 * spells its addresses from it and not from the request: behind a proxy that rewrites the path
	 * the request's own context path would name nothing out there.
	 */
	public void testAPublicAddressSpellsTheCard() throws Exception {
		_publicUrl = "https://photos.example.org/album";
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/s/" + token + "/"));
		assertTrue(html, html.contains(
			"<meta property=\"og:url\" content=\"https://photos.example.org/album/s/" + token + "/\">"));
		assertTrue(html, html.contains("<meta property=\"og:image\" content=\"https://photos.example.org/album/s/"
			+ token + "/cover.jpg\">"));
		assertTrue("The page's own base stays relative: " + html,
			html.contains("<base href=\"/valbum/s/" + token + "/\">"));
	}

	/** A space's card under the public address. */
	public void testAPublicAddressSpellsASpacesCard() throws Exception {
		_publicUrl = "https://photos.example.org";
		multi("alice", "bob");
		String token = share("alice", ZOO, Privacy.MEMBERS, Ratings.MIN);

		String html = body(get("/alice/s/" + token + "/"));
		assertTrue(html, html.contains(
			"<meta property=\"og:url\" content=\"https://photos.example.org/alice/s/" + token + "/\">"));
	}

	// --- Nothing is written. ---

	/** A card and a cover read; they never write a sidecar and never touch an original. */
	public void testNothingOfTheLibraryIsWritten() throws Exception {
		single();
		String token = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);
		String before = fingerprint(_base);

		assertEquals(HttpServletResponse.SC_OK, get("/s/" + token + "/").status());
		assertEquals(HttpServletResponse.SC_OK, get("/s/" + token + "/cover.jpg").status());
		assertEquals(HttpServletResponse.SC_OK, get("/s/" + token + "/cover.jpg").status());

		assertEquals("Only the generated previews may appear, and they are not the library.", before,
			fingerprint(_base));
	}

	// --- The harness. ---

	/** A single-space server on the base folder. */
	private void single() throws Exception {
		library(_base);
		_spaces = Spaces.detect(_base, SpaceMode.SINGLE, AuthMode.WRITES, InviteMode.MEMBERS);
		_app = new ResourceServlet(_webRoot, Settings.DATA_PREFIX, "s", "i");
		ImageServlet data = new ImageServlet(_base.toFile(), _spaces.single().getAuth());
		data.init(TestSpaces.config());
		_data.put("", data);
		SharePreview preview = new SharePreview(_spaces, _data::get);
		preview.setPublicUrl(_publicUrl);
		_app.setPageDecorator(preview);
		_app.setSessionResource(preview);
		_app.init(TestSpaces.config());
	}

	/** A multi-space server hosting the given spaces, each with a library of its own. */
	private void multi(String... segments) throws Exception {
		for (String segment : segments) {
			Path root = _base.resolve(segment);
			Files.createDirectories(root.resolve(".valbum"));
			Files.write(root.resolve(".valbum").resolve("space.json"),
				"{\"anonymous\":\"public\"}".getBytes(StandardCharsets.UTF_8));
			library(root);
		}
		_spaces = Spaces.detect(_base, null, AuthMode.WRITES, InviteMode.MEMBERS);
		assertEquals(SpaceMode.MULTI, _spaces.getMode());
		_app = new ResourceServlet(_webRoot, Settings.DATA_PREFIX, "s", "i");
		_app.setBaseSegments(_spaces.segments());
		_front = new SpaceServlet(_spaces, _app);
		SharePreview preview = new SharePreview(_spaces, _front::dataOf);
		preview.setPublicUrl(_publicUrl);
		_app.setPageDecorator(preview);
		_app.setSessionResource(preview);
		_front.init(TestSpaces.config());
	}

	/** The albums every space of this test holds. */
	private static void library(Path root) throws Exception {
		album(root, ZOO, "[\"AlbumInfo\",{\"title\":\"Zoo\",\"subTitle\":\"A day out\","
			+ "\"indexPicture\":{\"image\":\"members.jpg\"},\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"public.jpg\",\"width\":4,\"height\":3}],"
			+ "[\"ImagePart\",{\"name\":\"members.jpg\",\"width\":4,\"height\":3,\"privacy\":1}]]}]",
			"public.jpg", "members.jpg");
		album(root, TRIP, "[\"AlbumInfo\",{\"title\":\"Trip\",\"date\":" + TRIP_DATE + ","
			+ "\"indexPicture\":{\"image\":\"private.jpg\"},\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"public.jpg\",\"width\":4,\"height\":3}],"
			+ "[\"ImagePart\",{\"name\":\"private.jpg\",\"width\":4,\"height\":3,\"privacy\":2}]]}]",
			"public.jpg", "private.jpg");
		album(root, VAULT, "[\"AlbumInfo\",{\"title\":\"Vault\",\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"secret.jpg\",\"width\":4,\"height\":3,\"privacy\":2}]]}]",
			"secret.jpg");
		Files.createDirectories(root.resolve(HOLIDAYS));
		Files.write(root.resolve(HOLIDAYS).resolve("index.json"),
			("[\"ListingInfo\",{\"title\":\"" + AWKWARD.replace("\"", "\\\"") + "\"}]")
				.getBytes(StandardCharsets.UTF_8));
		album(root, HOLIDAYS + "/Alps", "[\"AlbumInfo\",{\"title\":\"Alps\",\"date\":" + ALPS_DATE + ","
			+ "\"indexPicture\":{\"image\":\"alps.jpg\"},\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"alps.jpg\",\"width\":4,\"height\":3}]]}]", "alps.jpg");
		album(root, HOLIDAYS + "/Rejected", "[\"AlbumInfo\",{\"title\":\"Rejected\",\"date\":" + TRIP_DATE + ","
			+ "\"indexPicture\":{\"image\":\"rejected.jpg\"},\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"rejected.jpg\",\"width\":4,\"height\":3,\"rating\":-1}],"
			+ "[\"ImagePart\",{\"name\":\"kept.jpg\",\"width\":4,\"height\":3}]]}]",
			"rejected.jpg", "kept.jpg");
	}

	/** An album folder with the given sidecar and a tiny JPEG of its own for each name. */
	private static void album(Path root, String path, String sidecar, String... images) throws Exception {
		Path folder = root.resolve(path);
		Files.createDirectories(folder);
		Files.write(folder.resolve("index.json"), sidecar.getBytes(StandardCharsets.UTF_8));
		for (String image : images) {
			BufferedImage contents = new BufferedImage(4, 3, BufferedImage.TYPE_3BYTE_BGR);
			contents.setRGB(0, 0, (path + "/" + image).hashCode() & 0xFFFFFF);
			ImageIO.write(contents, "jpg", folder.resolve(image).toFile());
		}
	}

	/** The authentication of the given space. */
	private AuthService auth(String segment) {
		return _spaces.bySegment(segment).getAuth();
	}

	/** Issues a link on the given album of the given space and answers its token. */
	private String share(String segment, String path, int maxPrivacy, int minRating) throws Exception {
		return share(segment, path, maxPrivacy, minRating, "");
	}

	private String share(String segment, String path, int maxPrivacy, int minRating, String label)
			throws Exception {
		return share(segment, path, maxPrivacy, minRating, label, "");
	}

	private String share(String segment, String path, int maxPrivacy, int minRating, String label,
			String expires) throws Exception {
		ShareStore shares = auth(segment).getShares();
		return shares.create("admin", path, label, expires, maxPrivacy, minRating).getToken();
	}

	/** The preview the album itself would be served with. */
	private byte[] preview(String album, String image) throws Exception {
		File file = _base.resolve(album).resolve(image).toFile();
		return Files.readAllBytes(PreviewCache.createPreview(file).toPath());
	}

	private FakeResponse get(String pathInfo) throws Exception {
		HttpServletRequest request =
			TestSpaces.request("GET", pathInfo, new HashMap<>(), new HashMap<>(), new byte[0], null);
		FakeResponse response = new FakeResponse();
		if (_front != null) {
			_front.service(request, response.response());
		} else {
			_app.service(request, response.response());
		}
		return response;
	}

	private static String body(FakeResponse response) {
		assertEquals("Expected a page, got: " + response.body(), HttpServletResponse.SC_OK, response.status());
		return response.body();
	}

	private static ErrorInfo error(FakeResponse response) throws Exception {
		Resource resource =
			Resource.readResource(new JsonReader(new ReaderAdapter(new StringReader(response.body()))));
		assertTrue("Expected an error, got: " + resource, resource instanceof ErrorInfo);
		return (ErrorInfo) resource;
	}

	/** A fingerprint of the library: every file that is not a generated preview. */
	private static String fingerprint(Path root) throws Exception {
		MessageDigest digest = MessageDigest.getInstance("SHA-256");
		List<Path> files = new ArrayList<>();
		try (Stream<Path> walk = Files.walk(root)) {
			walk.filter(Files::isRegularFile)
				.filter(file -> !file.toString().contains(PreviewCache.CACHE_DIRECTORY_NAME))
				.forEach(files::add);
		}
		files.sort(Comparator.comparing(Path::toString));
		for (Path file : files) {
			digest.update(root.relativize(file).toString().getBytes(StandardCharsets.UTF_8));
			digest.update(Files.readAllBytes(file));
		}
		StringBuilder result = new StringBuilder();
		for (byte b : digest.digest()) {
			result.append(String.format("%02x", Byte.valueOf(b)));
		}
		return result.toString();
	}

	private static void delete(Path dir) throws Exception {
		if (dir == null || !Files.exists(dir)) {
			return;
		}
		try (Stream<Path> files = Files.walk(dir)) {
			files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
		}
	}

	/** Probe: a deep link below the share base carries the card of the shared folder, not of the route. */
	public void testProbeADeepLinkBelowTheShareBaseCarriesTheCard() throws Exception {
		single();
		String token = share("", HOLIDAYS, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse page = get("/s/" + token + "/Alps/");
		assertEquals(HttpServletResponse.SC_OK, page.status());
		String html = page.body();
		assertTrue(html, html.contains("og:title"));
		assertTrue("The card names the shared folder.", html.contains("Alice &amp; &lt;Bob&gt; &quot;2024&quot;"));
		assertTrue(html, html.contains("/s/" + token + "/cover.jpg"));
		assertTrue("The deep link keeps the session base: " + html, html.contains("/s/" + token + "/\">"));
	}

	/** Probe: a folder whose newest child has no picture is drawn with the next child that has one. */
	public void testProbeAFolderSkipsAChildWithoutAPicture() throws Exception {
		album(_base, HOLIDAYS + "/Empty", "[\"AlbumInfo\",{\"title\":\"Empty\",\"date\":" + (ALPS_DATE + 86400000L) + ",\"parts\":[]}]");
		single();
		String token = share("", HOLIDAYS, Privacy.MEMBERS, Ratings.MIN);

		FakeResponse cover = get("/s/" + token + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("Expected the first child that has a picture.",
			Arrays.equals(preview(HOLIDAYS + "/Alps", "alps.jpg"), cover.bodyBytes()));
		assertTrue(get("/s/" + token + "/").body().contains("og:image"));
	}

	/** Probe: two links on one album are independent — deleting one leaves the other's card whole. */
	public void testProbeDeletingOneLinkLeavesTheOtherWhole() throws Exception {
		single();
		String first = share("", ZOO, Privacy.MEMBERS, Ratings.MIN);
		String second = share("", ZOO, Privacy.PUBLIC, Ratings.MIN);
		auth("").deleteLink(auth("").getShares().lookup(first).getId());

		assertEquals(HttpServletResponse.SC_GONE, get("/s/" + first + "/cover.jpg").status());
		FakeResponse cover = get("/s/" + second + "/cover.jpg");
		assertEquals(cover.body(), HttpServletResponse.SC_OK, cover.status());
		assertTrue("A public link shows the public image, not the members-only index picture.",
			Arrays.equals(preview(ZOO, "public.jpg"), cover.bodyBytes()));
		String html = get("/s/" + second + "/").body();
		assertTrue(html, html.contains("og:image") && html.contains("/s/" + second + "/cover.jpg"));
		assertFalse(get("/s/" + first + "/").body().contains("og:"));
	}

}
