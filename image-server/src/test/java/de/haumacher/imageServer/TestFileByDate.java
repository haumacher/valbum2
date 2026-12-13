/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.AuthMode;
import de.haumacher.imageServer.auth.AuthService;
import de.haumacher.imageServer.auth.Privacy;
import de.haumacher.imageServer.auth.Ratings;
import de.haumacher.imageServer.auth.Rights;
import de.haumacher.imageServer.auth.ShareStore;
import de.haumacher.imageServer.shared.model.CreateResult;
import de.haumacher.imageServer.shared.model.PairResponse;
import de.haumacher.imageServer.shared.model.Placement;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.File;
import java.io.IOException;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Stream;
import junit.framework.TestCase;

/**
 * Test case for an album created from the folder picker, which is filed by its own date (issue
 * #330): <code>PUT &lt;folder&gt;/&lt;name&gt;?file=date</code> looks from the folder asked for
 * upwards for the nearest folder carrying a placement rule (issue #48) and creates the album there.
 *
 * <p>
 * The served library lies one folder below the temporary folder, so that a rule above the space
 * root can be put where no walk may reach it.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestFileByDate extends TestCase {

	private static final String ALBUM_JSON = "[\"AlbumInfo\",{\"title\":\"X\",\"parts\":[]}]";

	private static final String NAME = "2026-01-05 X";

	/** The folder the library lies in: nothing of it is served. */
	private Path _outer;

	/** The space root. */
	protected Path _base;

	private final List<ImageServlet> _servlets = new ArrayList<>();

	private ImageServlet _servlet;

	private String _token;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_outer = Files.createTempDirectory("valbum-file-by-date-test");
		_base = Files.createDirectories(_outer.resolve("library"));
	}

	@Override
	protected void tearDown() throws Exception {
		for (ImageServlet servlet : _servlets) {
			servlet.destroy();
		}
		_servlets.clear();
		_servlet = null;
		if (_outer != null) {
			try (Stream<Path> files = Files.walk(_outer)) {
				files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
			}
		}
		super.tearDown();
	}

	// --- The bug: the album stays in the year folder the picker happened to show. ---

	public void testWithoutTheParameterTheAlbumStaysInTheYearFolderAsked() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));

		CreateResult result = create("/2019/" + NAME, false, token());

		assertEquals("A year folder carries no rule: the album stays where it was asked.", "2019/" + NAME,
			result.getPath());
		assertEquals("", result.getMessage());
		assertTrue(_base.resolve("2019/" + NAME + "/index.json").toFile().exists());
		assertFalse(_base.resolve("2026").toFile().exists());
	}

	public void testFiledByDateTheAlbumLandsInItsOwnYear() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));

		CreateResult result = create("/2019/" + NAME, true, token());

		assertEquals("2026/" + NAME, result.getPath());
		assertEquals(PlacementRule.filedIn("2026"), result.getMessage());
		assertTrue("The year folder is created where missing.",
			_base.resolve("2026/" + NAME + "/index.json").toFile().exists());
		assertFalse("Nothing is left where it was asked for.", _base.resolve("2019/" + NAME).toFile().exists());
	}

	public void testTheListingOfTheYearShowsItAndTheFolderAskedDoesNot() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));
		// Read once before, so that a stale answer would show.
		json("/2019/");
		json("/");

		create("/2019/" + NAME, true, token());

		assertTrue("The new year folder is in the listing at once.", json("/").contains("\"name\":\"2026\""));
		assertTrue(json("/2026/").contains("\"name\":\"" + NAME + "\""));
		assertFalse(json("/2019/").contains(NAME));
	}

	// --- Where nothing files by date. ---

	public void testASpaceWithoutAnyRuleCreatesWhereAsked() throws Exception {
		Files.createDirectories(_base.resolve("2019"));

		CreateResult result = create("/2019/" + NAME, true, token());

		assertEquals("2019/" + NAME, result.getPath());
		assertEquals("", result.getMessage());
		assertTrue(_base.resolve("2019/" + NAME + "/index.json").toFile().exists());
	}

	public void testAnAlbumWithoutADateStaysWhereAsked() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));

		CreateResult result = create("/2019/Trip", true, token());

		assertEquals("Nothing dates it, so nothing files it.", "2019/Trip", result.getPath());
		assertEquals("", result.getMessage());
	}

	public void testTheFolderAskedFilesByItsOwnRule() throws Exception {
		rule("", Placement.BY_YEAR);
		rule("Family", Placement.BY_YEAR_MONTH);

		CreateResult result = create("/Family/" + NAME, true, token());

		assertEquals("The nearest rule is the folder's own.", "Family/2026/2026-01/" + NAME, result.getPath());
		assertEquals(PlacementRule.filedIn("2026/2026-01"), result.getMessage());
	}

	// --- The rule found upwards. ---

	public void testAMonthRuleFilesIntoTheMonth() throws Exception {
		rule("", Placement.BY_YEAR_MONTH);
		Files.createDirectories(_base.resolve("2019/2019-07"));

		CreateResult result = create("/2019/2019-07/" + NAME, true, token());

		assertEquals("2026/2026-01/" + NAME, result.getPath());
		assertEquals(PlacementRule.filedIn("2026/2026-01"), result.getMessage());
		assertTrue(_base.resolve("2026/2026-01/" + NAME + "/index.json").toFile().exists());
	}

	public void testANestedStartWalksUpTwoLevels() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019/Sub"));

		CreateResult result = create("/2019/Sub/" + NAME, true, token());

		assertEquals("2026/" + NAME, result.getPath());
		assertFalse(_base.resolve("2019/Sub/" + NAME).toFile().exists());
	}

	public void testTheNearestRuleWins() throws Exception {
		rule("", Placement.BY_YEAR_MONTH);
		rule("Family", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("Family/2019"));

		CreateResult result = create("/Family/2019/" + NAME, true, token());

		assertEquals("Family/2026/" + NAME, result.getPath());
		assertEquals(PlacementRule.filedIn("2026"), result.getMessage());
	}

	public void testTheDateOfTheRequestFilesTheAlbum() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));
		long date = AlbumDate.ofFolderName("2026-03-01").millis();

		FakeResponse response = createResponse("/2019/Trip",
			"[\"AlbumInfo\",{\"title\":\"Trip\",\"date\":" + date + ",\"parts\":[]}]", true, token());

		assertEquals(HttpServletResponse.SC_OK, response.status());
		assertEquals("2026/Trip", CreateResult.readCreateResult(reader(response.body())).getPath());
	}

	public void testATakenNameInTheYearIsRefused() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));
		Files.createDirectories(_base.resolve("2026/" + NAME));

		FakeResponse response = createResponse("/2019/" + NAME, ALBUM_JSON, true, token());

		assertEquals(HttpServletResponse.SC_CONFLICT, response.status());
		assertFalse(_base.resolve("2019/" + NAME).toFile().exists());
		assertFalse(_base.resolve("2026/" + NAME + "/index.json").toFile().exists());
	}

	// --- Where the walk stops. ---

	public void testARuleAboveTheSpaceRootIsNeverUsed() throws Exception {
		Files.write(_outer.resolve("index.json"),
			"[\"ListingInfo\",{\"title\":\"Outer\",\"placement\":\"BY_YEAR\"}]".getBytes(StandardCharsets.UTF_8));
		Files.createDirectories(_base.resolve("2019"));

		CreateResult result = create("/2019/" + NAME, true, token());

		assertEquals("2019/" + NAME, result.getPath());
		assertFalse(_outer.resolve("2026").toFile().exists());
		assertFalse(_base.resolve("2026").toFile().exists());
	}

	/**
	 * A link opening <code>2019</code> alone, whose holder may add there: the rule of the library
	 * above lies outside what the link reaches, so the album is created where it was asked -- and
	 * not refused.
	 */
	public void testALinkOnTheYearFolderCreatesInIt() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));
		String link = link("2019", Rights.EDIT);

		CreateResult result = create("/" + NAME, true, link);

		assertEquals("Spelled from the link's root.", NAME, result.getPath());
		assertEquals("", result.getMessage());
		assertTrue(_base.resolve("2019/" + NAME + "/index.json").toFile().exists());
		assertFalse(_base.resolve("2026").toFile().exists());
	}

	/** Only adding photos is no creation of an album, with the parameter as without it. */
	public void testALinkThatMayOnlyAddCreatesNoAlbum() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));
		String link = link("2019", Rights.CONTRIBUTE);

		FakeResponse without = createResponse("/" + NAME, ALBUM_JSON, false, link);
		FakeResponse with = createResponse("/" + NAME, ALBUM_JSON, true, link);

		assertEquals(HttpServletResponse.SC_FORBIDDEN, without.status());
		assertEquals("The same answer as today.", without.status(), with.status());
		assertEquals(without.body(), with.body());
		assertFalse(_base.resolve("2019/" + NAME).toFile().exists());
		assertFalse(_base.resolve("2026").toFile().exists());
	}

	public void testNothingIsFiledOutOfTheInbox() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("Inbox"));

		FakeResponse without = createResponse("/Inbox/" + NAME, ALBUM_JSON, false, token());
		// Whatever today's answer left behind is taken away again before the second request.
		try (Stream<Path> files = Files.walk(_base.resolve("Inbox"))) {
			files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
		}
		Files.createDirectories(_base.resolve("Inbox"));
		FakeResponse with = createResponse("/Inbox/" + NAME, ALBUM_JSON, true, token());

		assertEquals("The inbox answers as it does today.", without.status(), with.status());
		assertEquals(without.body(), with.body());
		assertEquals(HttpServletResponse.SC_OK, with.status());
		assertEquals("Inbox/" + NAME, CreateResult.readCreateResult(reader(with.body())).getPath());
		assertFalse("Nothing is filed out of the inbox into a year.", _base.resolve("2026").toFile().exists());
	}

	// --- Helpers. ---

	/** Gives the given folder the given placement rule, as its folder editor would. */
	protected void rule(String folder, Placement placement) throws IOException {
		Path path = folder.isEmpty() ? _base : _base.resolve(folder);
		Files.createDirectories(path);
		Files.write(path.resolve("index.json"),
			("[\"ListingInfo\",{\"title\":\"Folder\",\"placement\":\"" + placement.protocolName() + "\"}]")
				.getBytes(StandardCharsets.UTF_8));
	}

	protected CreateResult create(String pathInfo, boolean fileByDate, String token) throws Exception {
		FakeResponse response = createResponse(pathInfo, ALBUM_JSON, fileByDate, token);
		assertEquals("The creation failed: " + response.body(), HttpServletResponse.SC_OK, response.status());
		return CreateResult.readCreateResult(reader(response.body()));
	}

	private FakeResponse createResponse(String pathInfo, String body, boolean fileByDate, String token)
			throws Exception {
		Map<String, String> parameters =
			fileByDate ? Collections.singletonMap(ImageServlet.FILE_PARAMETER, ImageServlet.FILE_BY_DATE) : Collections.emptyMap();
		FakeResponse response = new FakeResponse();
		servlet().doPut(request(pathInfo, "application/json", body, token, parameters), response.response());
		return response;
	}

	protected String json(String pathInfo) throws Exception {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("type", "json");
		// Signed in before the servlet exists, which reads the devices once.
		String token = token();
		FakeResponse response = new FakeResponse();
		servlet().doGet(request(pathInfo, null, "", token, parameters), response.response());
		assertEquals("Reading failed: " + response.body(), HttpServletResponse.SC_OK, response.status());
		return response.body();
	}

	private static JsonReader reader(String contents) {
		return new JsonReader(new ReaderAdapter(new StringReader(contents)));
	}

	private static HttpServletRequest request(String pathInfo, String contentType, String body, String token,
			Map<String, String> parameters) {
		Map<String, String> headers = new HashMap<>();
		if (token != null) {
			headers.put("Authorization", "Bearer " + token);
		}
		return TestImageServletPut.request(pathInfo, contentType, body.getBytes(StandardCharsets.UTF_8), headers,
			parameters);
	}

	/** The token of the signed-in library owner; the sign-in happens before the servlet exists. */
	protected String token() throws Exception {
		if (_token == null) {
			PairResponse response = Codes.signInAdmin(new AuthService(AuthMode.WRITES, _base), "Phone", "haui");
			_token = response.getToken();
		}
		return _token;
	}

	/** A share link of the owner's on the given folder with the given rights. */
	private String link(String path, String... rights) throws Exception {
		token();
		String owner = new AuthService(AuthMode.WRITES, _base).getUsers().getOwner().getName();
		ShareStore.Issued issued = new ShareStore(_base).create(owner, path, "Grandma", "", Privacy.PRIVATE,
			Ratings.MIN, Arrays.asList(rights));
		// A fresh servlet reads what was written behind its back.
		_servlet = null;
		return issued.getToken();
	}

	private ImageServlet servlet() throws IOException {
		if (_servlet == null) {
			_servlet = new ImageServlet(_base.toFile(), new AuthService(AuthMode.WRITES, _base));
			_servlets.add(_servlet);
		}
		return _servlet;
	}
}
