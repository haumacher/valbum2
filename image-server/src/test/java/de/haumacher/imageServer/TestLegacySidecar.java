/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.cache.AnalysisRecord;
import de.haumacher.imageServer.cache.ResourceCache;
import de.haumacher.imageServer.pipeline.FolderPipeline;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.FolderInfo;
import de.haumacher.imageServer.shared.model.FolderKind;
import de.haumacher.imageServer.shared.model.FolderResource;
import de.haumacher.imageServer.shared.model.ImageGroup;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.ListingInfo;
import de.haumacher.imageServer.shared.model.Orientation;
import de.haumacher.imageServer.shared.model.ThumbnailInfo;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.logging.Handler;
import java.util.logging.Level;
import java.util.logging.LogRecord;
import java.util.logging.Logger;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import javax.imageio.ImageIO;

/**
 * Test case for issue #336: an <code>index.json</code> of an old form is read, never written by
 * reading, and kept as <code>index.json.old</code> by the first save.
 *
 * <p>
 * The fixtures in <code>src/test/fixtures/legacy-sidecar/</code> are written from the readers and
 * models of the commits each names; the photographs are tiny JPEGs generated here.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestLegacySidecar extends SpaceTestCase {

	private static final String TOKEN = SharingFixture.ALICE;

	/** The status of a refusal, see {@link TestUnreadableSidecar}. */
	private static final int REFUSED = 422;

	private static final String ALBUM = "Library/2016-08-13 Holiday";

	private static final String ALBUM_NAME = "2016-08-13 Holiday";

	/** An album a save does not rename: its folder is named after the title of its sidecar. */
	static final String LAKE = "Library/2016-08-13 Lake";

	/** See {@link #LAKE}. */
	private static final String PARTY = "Library/2016-08-13 Summer party";

	/** A time in the past, so that a write is seen by its modification time. */
	static final long WRITTEN = 1500000000000L;

	private Captured _log;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_log = new Captured();
		_log.attach();
	}

	@Override
	protected void tearDown() throws Exception {
		_log.detach();
		super.tearDown();
	}

	@Override
	protected ImageServlet servlet() throws Exception {
		ImageServlet result = super.servlet();
		result.cache().setBackground(true);
		return result;
	}

	// --- Form 0: VAlbum 1 of 2016. ---

	/** The reported file opens: its photographs, sized and dated by the files, titled by the folder. */
	public void testTheReportedFileOpens() throws Exception {
		jpeg(ALBUM, "IMG_0001.JPG", 4, 3);
		jpeg(ALBUM, "IMG_0002.JPG", 4, 3);
		sidecar(ALBUM, "form0-reported.json");
		servlet();
		record(ALBUM);

		FakeResponse response = get("/" + ALBUM + "/", "json", TOKEN);
		assertEquals(response.body(), 200, response.status());
		AlbumInfo album = album(response);
		assertEquals(Arrays.asList("IMG_0001.JPG", "IMG_0002.JPG"), names(album));
		assertEquals("Holiday", album.getTitle());
		for (ImagePart image : images(album)) {
			assertEquals(4, image.getWidth());
			assertEquals(3, image.getHeight());
			assertEquals("The date the file says.", analysed(ALBUM, image.getName()).getDate(), image.getDate());
		}
		assertTrue(image(album, "IMG_0001.JPG").getDate() != 1471092925000L);
	}

	/**
	 * Form 0: the listed order (not the names'), a listed image that is gone dropped, a file not
	 * listed added, the values of an unknown meaning left out and logged.
	 */
	public void testForm0KeepsTheOrderAndReadsTheRestFromTheFiles() throws Exception {
		jpeg(ALBUM, "IMG_0001.JPG", 4, 3);
		jpeg(ALBUM, "IMG_0002.JPG", 4, 3);
		jpeg(ALBUM, "IMG_0003.JPG", 3, 4);
		jpeg(ALBUM, "IMG_0004.JPG", 2, 2);
		sidecar(ALBUM, "form0.json");
		servlet();
		record(ALBUM);

		AlbumInfo album = album(get("/" + ALBUM + "/", "json", TOKEN));
		List<String> names = names(album);
		assertFalse("Gone: dropped.", names.contains("IMG_0009.JPG"));
		assertTrue("Not listed: added.", names.contains("IMG_0004.JPG"));
		assertEquals(4, names.size());
		List<String> listed = new ArrayList<>(names);
		listed.remove("IMG_0004.JPG");
		assertEquals("The listed order.", Arrays.asList("IMG_0003.JPG", "IMG_0001.JPG", "IMG_0002.JPG"), listed);

		ImagePart third = image(album, "IMG_0003.JPG");
		assertEquals("The size the file says.", 3, third.getWidth());
		assertEquals(4, third.getHeight());
		assertTrue("The unknown orientation is left out.",
			third.getOrientation() == null || third.getOrientation() == Orientation.IDENTITY);
		assertNull("The crop of an unknown shape is left out.", image(album, "IMG_0001.JPG").getCrop());
		for (ImagePart image : images(album)) {
			assertEquals(analysed(ALBUM, image.getName()).getDate(), image.getDate());
		}

		assertEquals(1, _log.count(Level.INFO, "form 0"));
		assertEquals(1, _log.count(Level.WARNING, "$.images[0].orientation = ROTATE_90"));
		assertEquals(1, _log.count(Level.WARNING, "$.images[1].crop = {\"x\":100,\"y\":200,\"width\":2000,\"height\":1500}"));
	}

	// --- Form 1: album properties. ---

	/** An index picture given as a name (65162bc) becomes the picture uncropped. */
	public void testForm1WithAPictureByName() throws Exception {
		AlbumInfo album = openAlbum("form1-name.json", "a.jpg", "b.jpg");
		assertEquals("Hiking", album.getTitle());
		assertEquals("Black Forest", album.getSubTitle());
		ThumbnailInfo picture = album.getIndexPicture();
		assertEquals("b.jpg", picture.getImage());
		assertEquals("No zoom.", 0.0, picture.getScale());
		assertEquals(0.0, picture.getTx());
		assertEquals(0.0, picture.getTy());
		assertEquals(Arrays.asList("a.jpg", "b.jpg"), sortedNames(album));
		assertEquals(1, _log.count(Level.INFO, "form 1"));
	}

	/** A ThumbnailInfo (027aa4a to 3011c9f) keeps its framing. */
	public void testForm1WithAFramedPicture() throws Exception {
		AlbumInfo album = openAlbum("form1.json", "a.jpg", "b.jpg");
		assertEquals("Summer party", album.getTitle());
		assertEquals("July 2021", album.getSubTitle());
		assertPicture(album.getIndexPicture(), "b.jpg", 1.5, -10.0, 5.0);
	}

	// --- Form 2: a whole album as a plain object. ---

	/** 3045d44: plain images. */
	public void testForm2Of3045d44() throws Exception {
		AlbumInfo album = openAlbum("form2-3045d44.json", "a.jpg", "b.jpg", "c.jpg", "d.jpg");
		assertForm2(album);
		List<String> names = names(album);
		names.remove("d.jpg");
		assertEquals(Arrays.asList("c.jpg", "a.jpg", "b.jpg"), names);
	}

	/** fb6e193: typed parts in "images", a group. */
	public void testForm2Offb6e193() throws Exception {
		AlbumInfo album = openAlbum("form2-fb6e193.json", "a.jpg", "b.jpg", "c.jpg", "d.jpg");
		assertForm2(album);
		assertGroup(album);
	}

	/** 6719167 to 9e9c3e7: typed parts in "parts", a group. */
	public void testForm2Of6719167() throws Exception {
		AlbumInfo album = openAlbum("form2-6719167.json", "a.jpg", "b.jpg", "c.jpg", "d.jpg");
		assertForm2(album);
		assertGroup(album);
	}

	private void assertForm2(AlbumInfo album) {
		assertEquals("Lake", album.getTitle());
		assertEquals("A weekend", album.getSubTitle());
		assertPicture(album.getIndexPicture(), "c.jpg", 1.25, 0.0, -12.5);
		List<String> names = names(album);
		assertFalse("Gone: dropped.", names.contains("gone.jpg"));
		assertTrue("Not listed: added.", names.contains("d.jpg"));
		ImagePart c = image(album, "c.jpg");
		assertEquals(2, c.getRating());
		assertEquals("Sunset", c.getComment());
		assertEquals("What the file says.", 1631900000000L, c.getDate());
		assertEquals(640, c.getWidth());
		ImagePart a = image(album, "a.jpg");
		assertEquals(-1, a.getRating());
		assertEquals("Boats", a.getComment());
		assertEquals(1631900002000L, a.getDate());
		assertEquals(1, _log.count(Level.INFO, "form 2"));
		assertEquals("Navigation is no statement: nothing is logged for it.", 0, _log.count(Level.WARNING, "depth"));
	}

	private static void assertGroup(AlbumInfo album) {
		List<AlbumPart> parts = new ArrayList<>(album.getParts());
		parts.removeIf(part -> part instanceof ImagePart && "d.jpg".equals(((ImagePart) part).getName()));
		assertEquals(2, parts.size());
		assertEquals("c.jpg", ((ImagePart) parts.get(0)).getName());
		ImageGroup group = (ImageGroup) parts.get(1);
		assertEquals(Arrays.asList("a.jpg", "b.jpg"),
			group.getImages().stream().map(ImagePart::getName).collect(Collectors.toList()));
		assertEquals(1, group.getRepresentative());
	}

	// --- Form 3: a folder's entry. ---

	/** In a folder of photographs: an album with the entry's properties. */
	public void testForm3InAFolderOfPhotographs() throws Exception {
		AlbumInfo album = openAlbum("form3.json", "a.jpg", "b.jpg");
		assertEquals("Lake", album.getTitle());
		assertEquals("September", album.getSubTitle());
		assertPicture(album.getIndexPicture(), "b.jpg", 1.3, 2.0, -4.0);
		assertEquals(1, _log.count(Level.INFO, "form 3"));
	}

	/** In a folder of folders: that folder's title, and the picture of the child it names. */
	public void testForm3InAFolderOfFolders() throws Exception {
		String travel = "Library/Travel";
		String lake = travel + "/2021-09-18 Lake";
		jpeg(lake, "a.jpg", 4, 3);
		jpeg(lake, "b.jpg", 3, 4);
		sidecar(lake, "form3.json");
		sidecar(travel, "form3-folders.json");
		servlet();
		record(lake);
		record(travel);

		FakeResponse response = get("/" + travel + "/", "json", TOKEN);
		assertEquals(response.body(), 200, response.status());
		ListingInfo listing = listing(response);
		assertEquals("Travel", listing.getTitle());
		assertEquals("Lake", entry(listing, "2021-09-18 Lake").getTitle());

		FolderInfo tile = entry(listing(get("/Library/", "json", TOKEN)), "Travel");
		assertEquals(FolderKind.FOLDER, tile.getKind());
		assertEquals("Travel", tile.getTitle());
		assertNotNull("Its picture, not the placeholder.", tile.getIndexPicture());
		assertPicture(tile.getIndexPicture(), "2021-09-18 Lake/b.jpg", 1.3, 2.0, -4.0);
		assertEquals(1, _log.count(Level.WARNING, "$.subTitle = All our trips"));
	}

	// --- The listing above. ---

	/** The tile of an old-form album: its title, subtitle and picture, not the #254 placeholder. */
	public void testTheListingShowsTheTileOfAnOldForm() throws Exception {
		jpeg(ALBUM, "a.jpg", 4, 3);
		jpeg(ALBUM, "b.jpg", 3, 4);
		sidecar(ALBUM, "form1.json");
		servlet();
		record(ALBUM);

		FakeResponse response = get("/Library/", "json", TOKEN);
		assertEquals(response.body(), 200, response.status());
		FolderInfo tile = entry(listing(response), ALBUM_NAME);
		assertEquals(FolderKind.ALBUM, tile.getKind());
		assertEquals("Summer party", tile.getTitle());
		assertEquals("July 2021", tile.getSubTitle());
		assertPicture(tile.getIndexPicture(), "b.jpg", 1.5, -10.0, 5.0);
		assertEquals(2, tile.getImageCount());
	}

	// --- Opening is read-only. ---

	/** The album, the listing above and a thumbnail: index.json as it was, no new file in the folder. */
	public void testOpeningChangesNoFile() throws Exception {
		jpeg(ALBUM, "IMG_0001.JPG", 4, 3);
		jpeg(ALBUM, "IMG_0002.JPG", 4, 3);
		jpeg(ALBUM, "IMG_0003.JPG", 3, 4);
		Path index = sidecar(ALBUM, "form0.json");
		servlet();
		record(ALBUM);
		// The background's own files of the folder (its hashes), which it makes for every folder.
		background(ALBUM);
		byte[] bytes = Files.readAllBytes(index);
		long modified = Files.getLastModifiedTime(index).toMillis();
		List<String> entries = entries(ALBUM);

		assertEquals(200, get("/" + ALBUM + "/", "json", TOKEN).status());
		assertEquals(200, get("/Library/", "json", TOKEN).status());
		int thumbnail = get("/" + ALBUM + "/IMG_0001.JPG", "tn", TOKEN).status();
		assertTrue("Answered or being made: " + thumbnail, thumbnail == 200 || thumbnail == 202);
		background(ALBUM);
		assertEquals(200, get("/" + ALBUM + "/", "json", TOKEN).status());

		assertTrue("The same bytes.", Arrays.equals(bytes, Files.readAllBytes(index)));
		assertEquals("The same modification time.", modified, Files.getLastModifiedTime(index).toMillis());
		assertEquals("No new file.", entries, entries(ALBUM));
	}

	// --- The first save. ---

	/**
	 * A save writes today's form, which reads back equal, and keeps the old bytes as index.json.old;
	 * a second save leaves that file as it is.
	 */
	public void testTheFirstSaveKeepsTheOldFile() throws Exception {
		jpeg(LAKE, "c.jpg", 4, 3);
		jpeg(LAKE, "a.jpg", 3, 4);
		jpeg(LAKE, "b.jpg", 4, 3);
		Path index = sidecar(LAKE, "form2-fb6e193.json");
		byte[] old = Files.readAllBytes(index);
		servlet();
		record(LAKE);

		String before = get("/" + LAKE + "/", "json", TOKEN).body();
		FakeResponse saved = put("/" + LAKE + "/", before, TOKEN);
		assertEquals(saved.body(), 200, saved.status());

		String written = new String(Files.readAllBytes(index), StandardCharsets.UTF_8);
		assertTrue(written, written.startsWith("[\"AlbumInfo\","));
		Path kept = index.resolveSibling("index.json.old");
		assertTrue("The old bytes, exactly.", Arrays.equals(old, Files.readAllBytes(kept)));
		assertEquals("Its modification time, too.", WRITTEN, Files.getLastModifiedTime(kept).toMillis());
		assertEquals(Arrays.asList("index.json", "index.json.old"), sidecars(LAKE));

		String after = get("/" + LAKE + "/", "json", TOKEN).body();
		assertEquals("Read, written, read again: equal.", before, after);
		FolderResource reread = ResourceCache.readSidecar(_base.resolve(LAKE).toFile());
		assertTrue(reread instanceof AlbumInfo);
		assertEquals("Lake", ((AlbumInfo) reread).getTitle());

		// The second save: a backup of the typed file as every save makes one, the old file stays.
		Files.setLastModifiedTime(index, FileTime.fromMillis(WRITTEN + 1000));
		assertEquals(200, put("/" + LAKE + "/", after, TOKEN).status());
		assertTrue("Still the old-form file.", Arrays.equals(old, Files.readAllBytes(kept)));
		assertEquals(Arrays.asList("index.json", "index.json." + (WRITTEN + 1000), "index.json.old"), sidecars(LAKE));
	}

	/** Where index.json.old is taken, the old file goes to index.json.old.&lt;lastModified&gt;. */
	public void testATakenNameKeepsTheOldFileByItsTime() throws Exception {
		jpeg(PARTY, "a.jpg", 4, 3);
		jpeg(PARTY, "b.jpg", 3, 4);
		Path index = sidecar(PARTY, "form1.json");
		byte[] old = Files.readAllBytes(index);
		Path taken = index.resolveSibling("index.json.old");
		Files.write(taken, "someone else's".getBytes(StandardCharsets.UTF_8));
		servlet();
		record(PARTY);

		String album = get("/" + PARTY + "/", "json", TOKEN).body();
		assertEquals(200, put("/" + PARTY + "/", album, TOKEN).status());

		assertEquals("someone else's", new String(Files.readAllBytes(taken), StandardCharsets.UTF_8));
		Path kept = index.resolveSibling("index.json.old." + WRITTEN);
		assertTrue(Arrays.equals(old, Files.readAllBytes(kept)));
		assertTrue(new String(Files.readAllBytes(index), StandardCharsets.UTF_8).startsWith("[\"AlbumInfo\","));
	}

	/** A save that fails leaves the old file as index.json, readable, and no stray file. */
	public void testAFailedSaveLeavesTheOldFile() throws Exception {
		jpeg(PARTY, "a.jpg", 4, 3);
		jpeg(PARTY, "b.jpg", 3, 4);
		Path index = sidecar(PARTY, "form1.json");
		byte[] old = Files.readAllBytes(index);
		// Both names the old file could be kept under are taken by folders: the save cannot keep it.
		Files.createDirectories(index.resolveSibling("index.json.old"));
		Files.createDirectories(index.resolveSibling("index.json.old." + WRITTEN));
		servlet();
		record(PARTY);
		List<String> entries = entries(PARTY);

		String album = get("/" + PARTY + "/", "json", TOKEN).body();
		try {
			FakeResponse saved = put("/" + PARTY + "/", album, TOKEN);
			assertTrue(saved.body(), saved.status() != 200);
		} catch (java.io.IOException ex) {
			// The container answers it with a 500.
			assertTrue(ex.toString(), ex instanceof java.nio.file.FileAlreadyExistsException);
		}

		assertTrue("The old file, as it was.", Arrays.equals(old, Files.readAllBytes(index)));
		assertEquals(WRITTEN, Files.getLastModifiedTime(index).toMillis());
		assertEquals("No stray file.", entries, entries(PARTY));
		FakeResponse again = get("/" + PARTY + "/", "json", TOKEN);
		assertEquals(again.body(), 200, again.status());
		assertEquals("Summer party", album(again).getTitle());
	}

	// --- Still refused. ---

	/** An object of none of the old forms: refused with exactly what the typed reader said before. */
	public void testAnObjectOfNoKnownFormIsRefusedAsBefore() throws Exception {
		assertRefused("{\"foo\":1,\"bar\":[2]}", ResourceCache.UnreadableSidecar
			.message("Expected BEGIN_ARRAY but was BEGIN_OBJECT at line 1 column 2 path $"));
	}

	/** A known field of the wrong type. */
	public void testAKnownFieldOfTheWrongTypeIsRefused() throws Exception {
		assertRefused("{\"title\":{\"a\":1},\"sub-title\":\"x\"}", null);
		assertRefused("{\"images\":\"IMG_0001.JPG\"}", null);
		assertRefused("{\"title\":\"Lake\",\"indexPicture\":{\"image\":\"a.jpg\",\"scale\":\"broken\"}}", null);
		assertRefused("{\"images\":[{\"name\":\"a.jpg\",\"rating\":\"high\"}]}", null);
	}

	/** Broken JSON, and the fields of two forms in one object. */
	public void testBrokenOrMixedIsRefused() throws Exception {
		assertRefused("{\"title\":\"Lake\",", null);
		assertRefused("{\"sub-title\":\"a\",\"subTitle\":\"b\"}", null);
		assertRefused("{\"images\":[{\"name\":\"a.jpg\",\"dim\":{},\"rating\":1}]}", null);
	}

	private void assertRefused(String contents, String expected) throws Exception {
		restartServer();
		jpeg(ALBUM, "a.jpg", 4, 3);
		Path index = Files.createDirectories(_base.resolve(ALBUM)).resolve("index.json");
		Files.write(index, contents.getBytes(StandardCharsets.UTF_8));
		Files.setLastModifiedTime(index, FileTime.fromMillis(System.currentTimeMillis()));
		servlet();
		record(ALBUM);

		FakeResponse album = get("/" + ALBUM + "/", "json", TOKEN);
		assertEquals(album.body(), REFUSED, album.status());
		String message = errorMessage(album);
		if (expected != null) {
			assertEquals(expected, message);
		}
		assertTrue(message, message.startsWith("index.json of this album cannot be read: "));
		assertTrue(message, message.endsWith(" — repair or remove it"));

		FakeResponse put = put("/" + ALBUM + "/", "[\"AlbumInfo\",{\"title\":\"Overwritten\"}]", TOKEN);
		assertEquals(put.body(), REFUSED, put.status());
		assertEquals(contents, new String(Files.readAllBytes(index), StandardCharsets.UTF_8));
		assertEquals(Arrays.asList("index.json"), sidecars(ALBUM));
	}

	// --- The log. ---

	/** Two reads, one line naming the form. */
	public void testAnUpgradeIsLoggedOncePerFolder() throws Exception {
		jpeg(ALBUM, "a.jpg", 4, 3);
		sidecar(ALBUM, "form3.json");
		File dir = _base.resolve(ALBUM).toFile();
		ResourceCache.readSidecar(dir);
		ResourceCache.readSidecar(dir);
		assertEquals(1, _log.count(Level.INFO, "form 3"));
		assertEquals(1, _log.count(Level.INFO, dir.getAbsolutePath()));
	}

	// --- Today's form is untouched. ---

	/** A typed sidecar reads and saves exactly as before: a timestamped backup, no index.json.old. */
	public void testATypedSidecarIsUntouched() throws Exception {
		Path folder = Files.createDirectories(_base.resolve("Library/2025-06-01 Garden"));
		for (String name : new String[] { "index.json", "a.jpg", "b.jpg" }) {
			Files.copy(Path.of("src/test/fixtures/sidecar-2.13").resolve(name), folder.resolve(name));
		}
		Path index = folder.resolve("index.json");
		Files.setLastModifiedTime(index, FileTime.fromMillis(WRITTEN));
		byte[] old = Files.readAllBytes(index);
		servlet();
		record("Library/2025-06-01 Garden");

		FakeResponse response = get("/Library/2025-06-01 Garden/", "json", TOKEN);
		assertEquals(response.body(), 200, response.status());
		AlbumInfo album = album(response);
		assertEquals("Garden", album.getTitle());
		assertEquals(2, image(album, "b.jpg").getRating());
		assertEquals(0, _log.count(Level.INFO, ""));

		assertEquals(200, put("/Library/2025-06-01 Garden/", response.body(), TOKEN).status());
		assertEquals(Arrays.asList("index.json", "index.json." + WRITTEN), sidecars("Library/2025-06-01 Garden"));
		assertTrue(Arrays.equals(old, Files.readAllBytes(folder.resolve("index.json." + WRITTEN))));
		assertEquals(0, _log.count(Level.INFO, ""));
	}

	// --- Helpers. ---

	private AlbumInfo openAlbum(String fixture, String... files) throws Exception {
		int n = 0;
		for (String file : files) {
			jpeg(ALBUM, file, 4 + n, 3);
			n++;
		}
		sidecar(ALBUM, fixture);
		servlet();
		record(ALBUM);
		FakeResponse response = get("/" + ALBUM + "/", "json", TOKEN);
		assertEquals(response.body(), 200, response.status());
		return album(response);
	}

	private static void assertPicture(ThumbnailInfo picture, String image, double scale, double tx, double ty) {
		assertNotNull(picture);
		assertEquals(image, picture.getImage());
		assertEquals(scale, picture.getScale(), 1e-9);
		assertEquals(tx, picture.getTx(), 1e-9);
		assertEquals(ty, picture.getTy(), 1e-9);
	}

	protected Path sidecar(String folder, String fixture) throws Exception {
		Path index = Files.createDirectories(_base.resolve(folder)).resolve("index.json");
		Files.copy(Path.of("src/test/fixtures/legacy-sidecar").resolve(fixture), index);
		Files.setLastModifiedTime(index, FileTime.fromMillis(WRITTEN));
		return index;
	}

	private ImagePart analysed(String folder, String name) {
		return AnalysisRecord.read(_base.resolve(folder).toFile()).get(name).getPart();
	}

	private static List<ImagePart> images(AlbumInfo album) {
		List<ImagePart> result = new ArrayList<>();
		for (AlbumPart part : album.getParts()) {
			if (part instanceof ImagePart) {
				result.add((ImagePart) part);
			} else if (part instanceof ImageGroup) {
				result.addAll(((ImageGroup) part).getImages());
			}
		}
		return result;
	}

	protected static ImagePart image(AlbumInfo album, String name) {
		return images(album).stream().filter(image -> name.equals(image.getName())).findFirst().orElse(null);
	}

	private static List<String> names(AlbumInfo album) {
		return images(album).stream().map(ImagePart::getName).collect(Collectors.toList());
	}

	private static List<String> sortedNames(AlbumInfo album) {
		List<String> result = names(album);
		Collections.sort(result);
		return result;
	}

	/** The entries of the folder, the server's cache folder aside. */
	private List<String> entries(String folder) throws Exception {
		try (Stream<Path> files = Files.list(_base.resolve(folder))) {
			return files.map(file -> file.getFileName().toString())
				.filter(name -> !name.equals(PreviewCache.CACHE_DIRECTORY_NAME)).sorted().collect(Collectors.toList());
		}
	}

	protected List<String> sidecars(String folder) throws Exception {
		return entries(folder).stream().filter(name -> name.startsWith("index")).collect(Collectors.toList());
	}

	/** Every stage of the background for the given folder. */
	private void background(String path) throws Exception {
		for (FolderPipeline.Stage stage : FolderPipeline.Stage.values()) {
			servlet().index().pipeline().process(_base.resolve(path).toFile(), stage);
		}
	}

	/** What the background of a running server does for the given folder and the one above it. */
	protected void record(String path) throws Exception {
		servlet().index().pipeline().process(_base.resolve(path).toFile(), FolderPipeline.Stage.RECORD);
		servlet().index().pipeline().process(_base.resolve(path).getParent().toFile(), FolderPipeline.Stage.RECORD);
	}

	protected void jpeg(String folder, String name, int width, int height) throws Exception {
		Path dir = Files.createDirectories(_base.resolve(folder));
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		ImageIO.write(new BufferedImage(width, height, BufferedImage.TYPE_3BYTE_BGR), "jpg", out);
		Files.write(dir.resolve(name), out.toByteArray());
	}

	/** The lines the reader of the old forms logs. */
	private static final class Captured extends Handler {

		private static final Logger LOGGER = Logger.getLogger("de.haumacher.imageServer.cache.LegacySidecar");

		private final List<LogRecord> _records = Collections.synchronizedList(new ArrayList<>());

		private Level _level;

		void attach() {
			_level = LOGGER.getLevel();
			LOGGER.setLevel(Level.ALL);
			LOGGER.addHandler(this);
		}

		void detach() {
			LOGGER.removeHandler(this);
			LOGGER.setLevel(_level);
		}

		int count(Level level, String part) {
			synchronized (_records) {
				return (int) _records.stream()
					.filter(record -> record.getLevel() == level && record.getMessage().contains(part)
						&& (level != Level.INFO || record.getMessage().startsWith("Reading the index.json")))
					.count();
			}
		}

		@Override
		public void publish(LogRecord record) {
			_records.add(record);
		}

		@Override
		public void flush() {
			// Nothing to flush.
		}

		@Override
		public void close() {
			// Nothing to close.
		}
	}
}
