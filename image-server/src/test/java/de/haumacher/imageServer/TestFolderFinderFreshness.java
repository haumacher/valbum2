/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.Privacy;
import de.haumacher.imageServer.shared.model.FolderInfo;
import de.haumacher.imageServer.shared.model.FolderMatch;
import de.haumacher.imageServer.shared.model.FolderMatches;
import de.haumacher.imageServer.shared.model.ListingInfo;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.msgbuf.json.JsonWriter;
import de.haumacher.msgbuf.server.io.WriterAdapter;
import jakarta.servlet.http.HttpServletResponse;
import java.io.File;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;

/**
 * Test case for the freshness of the folder picker's search, issue #329: once the background runs,
 * a query answers from memory and touches the disk only for what it was told has changed; what
 * nobody told it of is found by the background walk; the suggestion of a move carries the listing
 * of the level it lies in.
 *
 * <p>
 * The library is the {@link SharingFixture} with these folders more, and thirty albums in
 * <code>Filler</code>, so that a walk could never pass for the reading of a changed folder:
 * </p>
 *
 * <pre>
 * 2022-02-02 Fasching         an album right below the root
 * 2023/2023-08-10 Ostsee      "Ostsee"
 * 2024/2024-05-20 Romantik    "Romantik am See"
 * Archive/Bromberg            "Bromberg"
 * Filed                       files by year, holding Filed/2023/2023-01-01 Neujahr
 * Filler/F00 .. Filler/F29    one album each
 * </pre>
 *
 * <p>
 * The root and the folders of folders have a sidecar, as if the background had recorded them: a
 * folder nobody recorded is answered as an album still being prepared, never as a listing.
 * </p>
 *
 * <p>
 * Every disk access of the finder goes through its {@link FolderFinder.Disk}, counted here by
 * {@link CountingDisk}.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestFolderFinderFreshness extends ShareTestCase {

	static final String FASCHING = "2022-02-02 Fasching";

	static final String OSTSEE = "2023/2023-08-10 Ostsee";

	static final String ROMANTIK = "2024/2024-05-20 Romantik";

	static final String BROMBERG = "Archive/Bromberg";

	static final String NEUJAHR = "Filed/2023/2023-01-01 Neujahr";

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		SharingFixture.album(_base, FASCHING, "Fasching", part("f.jpg", day(2022, 2, 2)), "f.jpg");
		SharingFixture.album(_base, OSTSEE, "Ostsee", part("o.jpg", day(2023, 8, 10)), "o.jpg");
		SharingFixture.album(_base, ROMANTIK, "Romantik am See", part("see.jpg", 0), "see.jpg");
		SharingFixture.album(_base, BROMBERG, "Bromberg", part("b.jpg", 0), "b.jpg");
		filedByYear("Filed");
		SharingFixture.album(_base, NEUJAHR, "Neujahr", part("n.jpg", day(2023, 1, 1)), "n.jpg");
		// Levels the background would have recorded as folders of folders: answered as listings.
		for (String level : Arrays.asList("", "2023", SharingFixture.YEAR, "Archive", "Filler")) {
			Files.write(Files.createDirectories(_base.resolve(level)).resolve("index.json"), ("[\"ListingInfo\",{\"title\":\"" + level + "\"}]")
				.getBytes(StandardCharsets.UTF_8));
		}
		for (int n = 0; n < 30; n++) {
			String name = "F" + (n < 10 ? "0" : "") + n;
			Path folder = Files.createDirectories(_base.resolve("Filler").resolve(name));
			Files.write(folder.resolve("index.json"),
				("[\"AlbumInfo\",{\"title\":\"Filler " + name + "\",\"parts\":[]}]").getBytes(StandardCharsets.UTF_8));
		}
		restartServer();
	}

	// --- Nothing changed, nothing read. ---

	public void testTwoQueriesInARowReadNothing() throws Exception {
		CountingDisk disk = started();
		assertEquals(Arrays.asList(ROMANTIK, BROMBERG), paths(find("rom")));
		assertEquals("Everything was read by the walk at the start.", 0, disk.total());
		assertEquals(Arrays.asList(ROMANTIK, BROMBERG), paths(find("rom")));
		assertEquals(Arrays.asList(SharingFixture.ZOO), paths(near(day(2024, 5, 3), null, SharingFixture.ALICE)));
		assertEquals("Nothing changed: the disk is not touched.", 0, disk.total());
	}

	public void testTheWalkStartsWithTheServerNotWithTheFirstRequest() throws Exception {
		ImageServlet servlet = servlet();
		CountingDisk disk = new CountingDisk(_base);
		servlet.folderFinder().setDisk(disk);
		servlet.startIndexing();
		servlet.folderFinder().awaitWalk();
		assertTrue("The first walk ran without anybody asking.", disk.background() > 0);
		assertEquals("No request ran.", 0, disk.total());
	}

	public void testTheFirstQueryDoesNotWaitForTheFirstWalk() throws Exception {
		ImageServlet servlet = servlet();
		servlet.cache().setBackground(true);
		CountingDisk disk = new CountingDisk(_base);
		CountDownLatch entered = new CountDownLatch(1);
		CountDownLatch release = new CountDownLatch(1);
		disk._beforeBackground = () -> {
			entered.countDown();
			await(release);
		};
		FolderFinder finder = servlet.folderFinder();
		finder.setDisk(disk);
		finder.start(_base.toFile());
		try {
			assertTrue(entered.await(10, TimeUnit.SECONDS));
			// The walk stands still in its first access to the disk: the query reads what it needs
			// itself, and answers in full.
			assertEquals(Arrays.asList(ROMANTIK, BROMBERG), paths(find("rom")));
			assertTrue("The query read for itself.", disk.total() > 0);
		} finally {
			release.countDown();
		}
		finder.awaitWalk();
		disk.reset();
		assertEquals(Arrays.asList(ROMANTIK, BROMBERG), paths(find("rom")));
		assertEquals(0, disk.total());
	}

	// --- What the server changes itself, the next query sees without a walk. ---

	public void testAFolderCreatedThroughTheApi() throws Exception {
		CountingDisk disk = started();
		FakeResponse created = put("/2023/2023-09-01 Ruegen/", "[\"AlbumInfo\",{\"title\":\"Ruegen\",\"parts\":[]}]",
			SharingFixture.ALICE);
		assertEquals(created.body(), HttpServletResponse.SC_OK, created.status());
		disk.reset();
		assertEquals(Arrays.asList("2023/2023-09-01 Ruegen"), paths(find("ruegen")));
		disk.assertNoWalk("", "2023", "2023/2023-09-01 Ruegen");
	}

	public void testAnAlbumFiledBelowTheFolderItWasCreatedIn() throws Exception {
		CountingDisk disk = started();
		// Filed by date, see put(...).
		FakeResponse created = put("/Filed/2023-03-03 Harz/",
			"[\"AlbumInfo\",{\"title\":\"Harz\",\"date\":" + day(2023, 3, 3) + ",\"parts\":[]}]", SharingFixture.ALICE);
		assertEquals(created.body(), HttpServletResponse.SC_OK, created.status());
		assertTrue("Filed into the year folder there is already.",
			_base.resolve("Filed/2023/2023-03-03 Harz").toFile().isDirectory());
		disk.reset();
		assertEquals(Arrays.asList("Filed/2023/2023-03-03 Harz"), paths(find("harz")));
		disk.assertNoWalk("", "Filed", "Filed/2023", "Filed/2023/2023-03-03 Harz");
	}

	public void testAFolderRenamedThroughTheApi() throws Exception {
		CountingDisk disk = started();
		FakeResponse renamed = put("/" + BROMBERG + "/", album("Danzig", 0), SharingFixture.ALICE);
		assertEquals(renamed.body(), HttpServletResponse.SC_OK, renamed.status());
		assertTrue(_base.resolve("Archive/Danzig").toFile().isDirectory());
		disk.reset();
		assertEquals(Arrays.asList("Archive/Danzig"), paths(find("danzig")));
		assertTrue(paths(find("bromberg")).isEmpty());
		disk.assertNoWalk("", "Archive", "Archive/Danzig");
	}

	public void testAFolderMovedThroughTheApi() throws Exception {
		CountingDisk disk = started();
		FakeResponse moved = move("/Archive/", "2023", SharingFixture.ALICE, "Bromberg");
		assertEquals(moved.body(), HttpServletResponse.SC_OK, moved.status());
		assertTrue(_base.resolve("2023/Bromberg").toFile().isDirectory());
		disk.reset();
		assertEquals(Arrays.asList("2023/Bromberg"), paths(find("bromberg")));
		disk.assertNoWalk("", "Archive", "2023", "2023/Bromberg");
	}

	public void testAFolderDeletedThroughTheApi() throws Exception {
		CountingDisk disk = started();
		Map<String, String> parameters = new HashMap<>();
		parameters.put("action", "delete");
		FakeResponse deleted = post("/Archive/", "{\"target\":\"\",\"names\":[{\"name\":\"Bromberg\"}]}",
			SharingFixture.ALICE, parameters);
		assertEquals(deleted.body(), HttpServletResponse.SC_OK, deleted.status());
		assertFalse(_base.resolve(BROMBERG).toFile().exists());
		disk.reset();
		assertTrue(paths(find("bromberg")).isEmpty());
		disk.assertNoWalk("", "Archive");
	}

	public void testASidecarSavedThroughTheApi() throws Exception {
		CountingDisk disk = started();
		// A subtitle renames nothing.
		FakeResponse saved = put("/" + OSTSEE + "/",
			"[\"AlbumInfo\",{\"title\":\"Ostsee\",\"subTitle\":\"Kreidefelsen\",\"date\":" + day(2023, 8, 10)
				+ ",\"parts\":[" + part("o.jpg", day(2023, 8, 10)) + "]}]",
			SharingFixture.ALICE);
		assertEquals(saved.body(), HttpServletResponse.SC_OK, saved.status());
		assertTrue(_base.resolve(OSTSEE).toFile().isDirectory());
		disk.reset();
		assertEquals(Arrays.asList(OSTSEE), paths(find("kreide")));
		disk.assertNoWalk("2023", OSTSEE);
	}

	public void testAChangedDateIsSuggestedWithoutAWalk() throws Exception {
		CountingDisk disk = started();
		assertEquals(Arrays.asList(OSTSEE), paths(near(day(2023, 8, 10), null, SharingFixture.ALICE)));
		FakeResponse saved = put("/" + OSTSEE + "/", album("Ostsee", day(2022, 2, 3)), SharingFixture.ALICE);
		assertEquals(saved.body(), HttpServletResponse.SC_OK, saved.status());
		assertTrue("The date renamed the folder.", _base.resolve("2023/2022-02-03 Ostsee").toFile().isDirectory());
		disk.reset();
		FolderMatches found = near(day(2022, 2, 3), null, SharingFixture.ALICE);
		assertEquals(Arrays.asList("2023/2022-02-03 Ostsee"), paths(found));
		disk.assertNoWalk("", "2023", "2023/2022-02-03 Ostsee");
	}

	// --- What the server does not see, the background walk finds. ---

	public void testAFolderCreatedBehindTheServersBackIsFoundByTheBackground() throws Exception {
		CountingDisk disk = started();
		ImageServlet servlet = servlet();
		Path harz = Files.createDirectories(_base.resolve("2023/2023-10-01 Harz"));
		Files.write(harz.resolve("index.json"), "[\"AlbumInfo\",{\"title\":\"Harz\",\"parts\":[]}]"
			.getBytes(StandardCharsets.UTF_8));

		assertTrue("Nobody told the finder.", paths(find("harz")).isEmpty());
		assertEquals("And the request walked nothing.", 0, disk.total());

		// A minute has passed: the next query starts the background walk, and is not held up by it.
		servlet.folderFinder().setRefreshMillis(0);
		find("harz");
		assertEquals("The walk is the background's, never the request's.", 0, disk.total());
		servlet.folderFinder().setRefreshMillis(FolderFinder.REFRESH_MILLIS);
		servlet.folderFinder().awaitWalk();
		assertTrue(disk.background() > 0);

		assertEquals(Arrays.asList("2023/2023-10-01 Harz"), paths(find("harz")));
		assertEquals("Read by the walk.", 0, disk.total());
	}

	public void testAtMostOneWalkAMinute() throws Exception {
		CountingDisk disk = started();
		for (int n = 0; n < 5; n++) {
			find("rom");
		}
		servlet().folderFinder().awaitWalk();
		assertEquals("The walk at the start was the last one.", 0, disk.background());
	}

	// --- The level comes with the suggestion. ---

	public void testTheSuggestionCarriesItsLevelAsTheListingRequestAnswersIt() throws Exception {
		started();
		for (String member : Arrays.asList(SharingFixture.ALICE, SharingFixture.BOB, SharingFixture.CAROL)) {
			FolderMatches found = near(day(2024, 5, 3), null, member);
			assertEquals(member, Arrays.asList(SharingFixture.ZOO), paths(found));
			assertNotNull(member, found.getListing());
			assertEquals("The level as the listing request answers it " + member + ".",
				listingJson("/" + SharingFixture.YEAR + "/", member), json(found.getListing()));
		}
	}

	public void testALevelAtTheTop() throws Exception {
		started();
		FolderMatches found = near(day(2022, 2, 2), null, SharingFixture.ALICE);
		assertEquals(Arrays.asList(FASCHING), paths(found));
		assertEquals(listingJson("/", SharingFixture.ALICE), json(found.getListing()));
	}

	public void testNoSuggestionNoLevel() throws Exception {
		started();
		FolderMatches found = near(day(2024, 5, 3), null, SharingFixture.DAVE);
		assertTrue("Dave may only look.", found.getFolders().isEmpty());
		assertNull(found.getListing());
	}

	public void testATextSearchCarriesNoLevel() throws Exception {
		started();
		assertNull(find("rom").getListing());
	}

	public void testAShareLinkIsAnsweredNoLevel() throws Exception {
		started();
		String token = issue("alice", "2024", "Grandma", "", Privacy.PUBLIC, 0);
		Map<String, String> parameters = nearParameters(day(2024, 5, 3), null);
		FakeResponse link = getWithParameters("/", token, parameters);
		assertEquals("A link sees what it was made for and is suggested nothing.", HttpServletResponse.SC_FORBIDDEN,
			link.status());
		assertFalse(link.body().contains("\"listing\""));
		assertFalse(link.body().contains("\"folders\""));
	}

	// --- Pictures, asked by the search of issue #332. ---

	public void testATextSearchWithPicturesCarriesTheListingsTiles() throws Exception {
		// The album picture of the zoo is a private photograph: the listing shows it alice, not carol.
		Path sidecar = _base.resolve(SharingFixture.ZOO).resolve("index.json");
		String contents = new String(Files.readAllBytes(sidecar), StandardCharsets.UTF_8);
		Files.write(sidecar, contents.replace("{\"title\":\"Zoo\",",
			"{\"title\":\"Zoo\",\"indexPicture\":{\"image\":\"private.jpg\",\"scale\":1.0},")
			.getBytes(StandardCharsets.UTF_8));
		restartServer();
		started();
		List<String> pictures = new ArrayList<>();
		for (String member : Arrays.asList(SharingFixture.ALICE, SharingFixture.CAROL)) {
			FolderMatches found = find("zoo", member, true);
			assertEquals(member, Arrays.asList(SharingFixture.ZOO), paths(found));
			FolderInfo tile = found.getFolders().get(0).getFolder();
			assertEquals("The tile as the listing request answers it " + member + ".",
				json(tileOf(listingJson("/" + SharingFixture.YEAR + "/", member), "2024-05-01 Zoo")), json(tile));
			pictures.add(tile.getIndexPicture() == null ? "" : tile.getIndexPicture().getImage());
		}
		assertEquals("private.jpg", pictures.get(0));
		assertFalse("Carol is never shown the private picture.", "private.jpg".equals(pictures.get(1)));
	}

	public void testATextSearchWithoutPicturesReadsNothingAndAnswersNone() throws Exception {
		CountingDisk disk = started();
		FolderMatches found = find("rom", SharingFixture.ALICE, false);
		assertEquals(Arrays.asList(ROMANTIK, BROMBERG), paths(found));
		for (FolderMatch match : found.getFolders()) {
			assertNull(match.getPath(), match.getFolder().getIndexPicture());
		}
		assertEquals(Arrays.asList(SharingFixture.ZOO), paths(near(day(2024, 5, 3), null, SharingFixture.ALICE)));
		assertEquals("Nothing changed: the disk is not touched.", 0, disk.total());
		find("rom", SharingFixture.ALICE, true);
		assertEquals("The finder itself reads nothing for the pictures either.", 0, disk.total());
	}

	public void testAShareLinkIsRefusedPictures() throws Exception {
		started();
		String token = issue("alice", "2024", "Grandma", "", Privacy.PUBLIC, 0);
		FakeResponse link = getWithParameters("/", token, findParameters("zoo", true));
		assertEquals(HttpServletResponse.SC_FORBIDDEN, link.status());
		assertFalse(link.body().contains("\"folders\""));
	}

	// --- The same answers as a fresh walk. ---

	public void testTheSameAnswersAsAFreshWalk() throws Exception {
		started();
		put("/2023/2023-09-01 Ruegen/", "[\"AlbumInfo\",{\"title\":\"Ruegen\",\"parts\":[]}]", SharingFixture.ALICE);
		put("/" + BROMBERG + "/", album("Danzig", 0), SharingFixture.ALICE);
		move("/2024/", "Archive", SharingFixture.ALICE, "2024-05-20 Romantik");
		put("/" + OSTSEE + "/", album("Ostsee", day(2023, 8, 20)), SharingFixture.ALICE);
		put("/Filed/2023-03-03 Harz/", "[\"AlbumInfo\",{\"title\":\"Harz\",\"date\":" + day(2023, 3, 3)
			+ ",\"parts\":[]}]", SharingFixture.ALICE);

		FolderFinder kept = servlet().folderFinder();
		PathInfo root = new PathInfo(_base);
		for (String text : Arrays.asList("o", "2023", "rom", "danzig", "filler", "ruegen", "harz", "see")) {
			assertEquals(text, describe(new FolderFinder().find(root, text, 200, p -> true)),
				describe(kept.find(root, text, 200, p -> true)));
		}
		for (long day : new long[] { day(2023, 8, 20), day(2023, 3, 1), day(2024, 5, 3), day(2022, 1, 1) }) {
			assertEquals(describe(new FolderFinder().nearest(root, day, null, 200, p -> true, p -> true)),
				describe(kept.nearest(root, day, null, 200, p -> true, p -> true)));
		}
	}

	// --- Concurrency. ---

	/**
	 * A change told while a query reads the very folder: the query may have read it before the
	 * change, but the next one reads it again.
	 */
	public void testAChangeToldWhileTheFolderIsReadIsNotLost() throws Exception {
		CountingDisk disk = started();
		FolderFinder finder = servlet().folderFinder();
		File bromberg = _base.resolve(BROMBERG).toFile();
		finder.changed(bromberg);
		AtomicReference<Runnable> once = new AtomicReference<>(() -> {
			// The write lands after the old sidecar was read, before what was read is kept.
			write(new File(bromberg, "index.json"), "[\"AlbumInfo\",{\"title\":\"Danzig\",\"parts\":[]}]");
			finder.changed(bromberg);
		});
		disk._afterTile = dir -> {
			if (dir.equals(bromberg.toPath().toAbsolutePath().normalize().toFile())) {
				Runnable change = once.getAndSet(null);
				if (change != null) {
					change.run();
				}
			}
		};
		assertEquals("Read before the write.", Arrays.asList(BROMBERG), paths(find("bromberg")));
		assertEquals("The change is not lost.", Arrays.asList(BROMBERG), paths(find("danzig")));
	}

	public void testChangesWhileQueriesRun() throws Exception {
		started();
		FolderFinder finder = servlet().folderFinder();
		PathInfo root = new PathInfo(_base);
		File album = _base.resolve(BROMBERG).toFile();
		AtomicReference<Throwable> failure = new AtomicReference<>();
		int rounds = 300;
		Thread writer = new Thread(() -> {
			try {
				for (int n = 0; n < rounds; n++) {
					write(new File(album, "index.json"), "[\"AlbumInfo\",{\"title\":\"Zz" + n + "\",\"parts\":[]}]");
					if (n % 10 == 0) {
						Files.createDirectories(new File(album, "sub" + n).toPath());
						finder.changedTree(album);
					} else {
						finder.changed(album);
					}
				}
			} catch (Throwable ex) {
				failure.set(ex);
			}
		});
		Thread reader = new Thread(() -> {
			try {
				while (writer.isAlive()) {
					finder.find(root, "zz", 200, p -> true);
					finder.nearest(root, day(2023, 8, 10), null, 5, p -> true, p -> true);
				}
			} catch (Throwable ex) {
				failure.set(ex);
			}
		});
		writer.start();
		reader.start();
		writer.join(60_000);
		reader.join(60_000);
		if (failure.get() != null) {
			throw new AssertionError(failure.get());
		}
		assertEquals("The last change is seen.", BROMBERG,
			paths(finder.find(root, "zz" + (rounds - 1), 200, p -> true)).get(0));
		assertTrue(paths(finder.find(root, "sub" + (rounds - 10), 200, p -> true))
			.contains(BROMBERG + "/sub" + (rounds - 10)));
	}

	// --- Helpers. ---

	/** The servlet with its finder kept current by the background, after its first walk. */
	protected CountingDisk started() throws Exception {
		ImageServlet servlet = servlet();
		servlet.cache().setBackground(true);
		CountingDisk disk = new CountingDisk(_base);
		FolderFinder finder = servlet.folderFinder();
		finder.setDisk(disk);
		finder.start(_base.toFile());
		finder.awaitWalk();
		disk.reset();
		return disk;
	}

	protected FolderMatches find(String text) throws Exception {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("type", ImageServlet.FOLDERS_TYPE);
		parameters.put(ImageServlet.FOLDERS_TEXT_PARAMETER, text);
		return FolderMatches.readFolderMatches(reader(body(getWithParameters("/", SharingFixture.ALICE, parameters))));
	}

	private FolderMatches find(String text, String token, boolean pictures) throws Exception {
		FakeResponse response = getWithParameters("/", token, findParameters(text, pictures));
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		return FolderMatches.readFolderMatches(reader(body(response)));
	}

	private static Map<String, String> findParameters(String text, boolean pictures) {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("type", ImageServlet.FOLDERS_TYPE);
		parameters.put(ImageServlet.FOLDERS_TEXT_PARAMETER, text);
		if (pictures) {
			parameters.put(ImageServlet.FOLDERS_PICTURES_PARAMETER, "true");
		}
		return parameters;
	}

	/** The tile of the given name in the given listing JSON. */
	private static FolderInfo tileOf(String listing, String name) throws Exception {
		for (FolderInfo tile : ((ListingInfo) Resource.readResource(reader(listing))).getFolders()) {
			if (tile.getName().equals(name)) {
				return tile;
			}
		}
		throw new AssertionError("No tile '" + name + "' in " + listing);
	}

	private static String json(FolderInfo tile) throws Exception {
		StringWriter buffer = new StringWriter();
		try (JsonWriter json = new JsonWriter(new WriterAdapter(buffer))) {
			tile.writeTo(json);
		}
		return buffer.toString();
	}

	protected FolderMatches near(long day, String source, String token) throws Exception {
		return FolderMatches.readFolderMatches(reader(body(getWithParameters("/", token, nearParameters(day, source)))));
	}

	private static Map<String, String> nearParameters(long day, String source) {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("type", ImageServlet.FOLDERS_TYPE);
		parameters.put(ImageServlet.FOLDERS_NEAR_PARAMETER, Long.toString(day));
		parameters.put(ImageServlet.FOLDERS_LIMIT_PARAMETER, "1");
		if (source != null) {
			parameters.put(ImageServlet.FOLDERS_SOURCE_PARAMETER, source);
		}
		return parameters;
	}

	private FakeResponse putWith(String pathInfo, String body, Map<String, String> parameters) throws Exception {
		FakeResponse response = new FakeResponse();
		Map<String, String> headers = new HashMap<>();
		headers.put("Authorization", "Bearer " + SharingFixture.ALICE);
		servlet().doPut(TestImageServletPut.request(pathInfo, "application/json", body.getBytes(StandardCharsets.UTF_8),
			headers, parameters), response.response());
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		return response;
	}

	/** A sidecar <code>PUT</code>; below <code>Filed</code> filed by date, as the app creates an album there. */
	@Override
	protected FakeResponse put(String pathInfo, String body, String token) throws Exception {
		if (pathInfo.startsWith("/Filed/")) {
			Map<String, String> parameters = new HashMap<>();
			parameters.put(ImageServlet.FILE_PARAMETER, ImageServlet.FILE_BY_DATE);
			return putWith(pathInfo, body, parameters);
		}
		return super.put(pathInfo, body, token);
	}

	/** The listing request's answer to the given caller, as the JSON of the resource it carries. */
	protected String listingJson(String path, String token) throws Exception {
		Resource listing = Resource.readResource(reader(body(get(path, "json", token))));
		assertTrue(listing instanceof ListingInfo);
		return json(listing);
	}

	protected static String json(Resource resource) throws Exception {
		StringWriter buffer = new StringWriter();
		try (JsonWriter json = new JsonWriter(new WriterAdapter(buffer))) {
			resource.writeTo(json);
		}
		return buffer.toString();
	}

	private static List<String> describe(FolderMatches matches) {
		List<String> result = new ArrayList<>();
		for (FolderMatch match : matches.getFolders()) {
			FolderInfo tile = match.getFolder();
			result.add(match.getPath() + "|" + tile.getTitle() + "|" + tile.getSubTitle() + "|" + tile.getKind() + "|"
				+ tile.getEffectiveDate());
		}
		result.add("more=" + matches.isMore());
		return result;
	}

	protected static List<String> paths(FolderMatches matches) {
		List<String> result = new ArrayList<>();
		for (FolderMatch match : matches.getFolders()) {
			result.add(match.getPath());
		}
		return result;
	}

	private static String album(String title, long date) {
		return "[\"AlbumInfo\",{\"title\":\"" + title + "\"" + (date == 0L ? "" : ",\"date\":" + date)
			+ ",\"parts\":[" + part("b.jpg", 0) + "]}]";
	}

	protected static String part(String name, long date) {
		return "[\"ImagePart\",{\"name\":\"" + name + "\",\"width\":4,\"height\":3" + (date == 0L ? "" : ",\"date\":" + date)
			+ "}]";
	}

	protected static long day(int year, int month, int day) {
		return LocalDate.of(year, month, day).atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();
	}

	private static void write(File file, String contents) {
		try {
			Files.write(file.toPath(), contents.getBytes(StandardCharsets.UTF_8));
		} catch (Exception ex) {
			throw new RuntimeException(ex);
		}
	}

	private static void await(CountDownLatch latch) {
		try {
			latch.await(30, TimeUnit.SECONDS);
		} catch (InterruptedException ex) {
			Thread.currentThread().interrupt();
		}
	}

	/**
	 * Counts the finder's access to the disk: in the thread of the test (the requests) by kind and
	 * folder, in any other thread (the background walk) as a sum.
	 */
	static final class CountingDisk implements FolderFinder.Disk {

		private final Thread _requests = Thread.currentThread();

		private final Path _base;

		private final Map<String, AtomicInteger> _counts = new ConcurrentHashMap<>();

		/** The folders listed in the thread of the test. */
		private final Set<String> _listed = ConcurrentHashMap.newKeySet();

		private final AtomicInteger _walkCalls = new AtomicInteger();

		CountingDisk(Path base) {
			_base = base.toAbsolutePath().normalize();
		}

		/** Runs before every access of the background walk; <code>null</code> for nothing. */
		volatile Runnable _beforeBackground;

		/** Runs after a tile was read in the thread of the test; <code>null</code> for nothing. */
		volatile Consumer<File> _afterTile;

		@Override
		public long modified(File file) {
			count("modified", file);
			return FILES.modified(file);
		}

		@Override
		public File[] list(File dir) {
			count("list", dir);
			return FILES.list(dir);
		}

		@Override
		public FolderInfo tile(File dir) {
			count("tile", dir);
			FolderInfo result = FILES.tile(dir);
			Consumer<File> after = _afterTile;
			if (after != null && Thread.currentThread() == _requests) {
				after.accept(dir);
			}
			return result;
		}

		@Override
		public boolean recorded(File dir) {
			count("recorded", dir);
			return FILES.recorded(dir);
		}

		@Override
		public long[] span(File dir, FolderInfo tile) {
			count("span", dir);
			return FILES.span(dir, tile);
		}

		private void count(String kind, File file) {
			if (Thread.currentThread() != _requests) {
				Runnable before = _beforeBackground;
				if (before != null) {
					before.run();
				}
				_walkCalls.incrementAndGet();
				return;
			}
			_counts.computeIfAbsent(kind, k -> new AtomicInteger()).incrementAndGet();
			if (kind.equals("list")) {
				_listed.add(file.getPath());
			}
		}

		/** Every access in the thread of the test since the last {@link #reset()}. */
		int total() {
			int result = 0;
			for (AtomicInteger count : _counts.values()) {
				result += count.get();
			}
			return result;
		}

		/** Every access of the background walk since the last {@link #reset()}. */
		int background() {
			return _walkCalls.get();
		}

		void reset() {
			_counts.clear();
			_listed.clear();
			_walkCalls.set(0);
		}

		/**
		 * Asserts that the queries since the last {@link #reset()} read no folder but the given ones
		 * (paths below the library, <code>""</code> for its root): the folders that changed and the
		 * ones above them, whose listing changed with them. And that they compared the file times of
		 * no other.
		 */
		void assertNoWalk(String... changed) {
			List<String> expected = Arrays.asList(changed);
			for (String folder : _listed) {
				String relative = _base.relativize(Path.of(folder)).toString().replace(File.separatorChar, '/');
				assertTrue("Read a folder that did not change: '" + relative + "' of " + _listed,
					expected.contains(relative));
			}
			AtomicInteger modified = _counts.get("modified");
			int times = modified == null ? 0 : modified.get();
			assertTrue("No file times compared beyond the changed folders: " + times, times <= 3 * changed.length);
		}
	}
}
