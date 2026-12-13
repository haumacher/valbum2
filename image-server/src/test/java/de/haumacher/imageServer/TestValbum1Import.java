/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.AuthMode;
import de.haumacher.imageServer.auth.AuthService;
import de.haumacher.imageServer.cache.ImageData;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.Crop;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Orientation;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.model.SearchAnd;
import de.haumacher.imageServer.shared.model.SearchQuery;
import de.haumacher.imageServer.shared.model.SearchText;
import de.haumacher.imageServer.shared.util.Orientations;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import jakarta.servlet.http.HttpServletResponse;
import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.PrintStream;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.TreeSet;
import java.util.stream.Stream;
import javax.imageio.ImageIO;
import junit.framework.TestCase;

/**
 * Taking over the <code>index.xml</code> of the first VAlbum, see {@link Valbum1Import} and issue
 * #339.
 *
 * <p>
 * The photographs are generated: small JPEGs of four coloured quarters (red top left, green top
 * right, blue bottom left, yellow bottom right of the stored pixels), some carrying an EXIF
 * orientation, so that a cut says which quarter it was cut from. The <code>index.xml</code> files
 * are written by the tests in the old format as issue #339 describes it.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestValbum1Import extends TestCase {

	private static final String NS = "http://www.haumacher.de/valbum";

	private static final Color RED = new Color(0xE0, 0x10, 0x10);

	private static final Color GREEN = new Color(0x10, 0xE0, 0x10);

	private static final Color BLUE = new Color(0x10, 0x10, 0xE0);

	private static final Color YELLOW = new Color(0xE0, 0xE0, 0x10);

	private Path _root;

	private Path _base;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_root = Files.createTempDirectory("valbum1-import-test");
		_base = _root.resolve("library");
		Files.createDirectories(_base);
	}

	@Override
	protected void tearDown() throws Exception {
		try (Stream<Path> files = Files.walk(_root)) {
			files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
		}
		super.tearDown();
	}

	// --- What is taken over. ---

	public void testTitleOrderDescriptionRatingAndPrivacyAreTakenOver() throws Exception {
		Path album = album("2005-08-24 Urlaub", "a.jpg", "b.jpg", "c.jpg", "extra.jpg");
		xml(album, "<album xmlns=\"" + NS + "\">\n"
			+ "  <title>  Urlaub am See </title>\n"
			+ "  <subtitle>Sommer 2005</subtitle>\n"
			+ picture("c.jpg", "<description quality=\"2\" privacy=\"0\">\n      Der Steg\n      am\tMorgen   \n    </description>")
			+ picture("a.jpg", "<description quality=\"-2\" privacy=\"2\">Verwackelt</description>")
			+ picture("gone.jpg", "<description>Weg</description>")
			+ picture("b.jpg", "<description privacy=\"1\"/>")
			+ "</album>\n");

		Valbum1Import.Report report = run(false);

		assertEquals(1, report.getImported());
		assertEquals(0, report.getFailed());
		String line = only(report);
		assertTrue(line, line.startsWith("2005-08-24 Urlaub: 3 picture(s) taken over"));
		assertTrue(line, line.contains("1 file(s) not listed (appended: extra.jpg)"));
		assertTrue(line, line.contains("1 picture(s) missing (gone.jpg)"));
		assertTrue(line, line.contains("0 value(s) ignored"));
		assertTrue(line, line.contains("0 view(s) dropped"));
		assertTrue(line, line.endsWith("no index.json before"));

		AlbumInfo stored = stored(album);
		assertEquals("Urlaub am See", stored.getTitle());
		assertEquals("Sommer 2005", stored.getSubTitle());
		assertEquals(Arrays.asList("c.jpg", "a.jpg", "b.jpg", "extra.jpg"), names(stored));
		ImagePart c = image(stored, "c.jpg");
		assertEquals("The indentation is collapsed.", "Der Steg am Morgen", c.getComment());
		assertEquals(2, c.getRating());
		assertEquals(0, c.getPrivacy());
		ImagePart a = image(stored, "a.jpg");
		assertEquals("Verwackelt", a.getComment());
		assertEquals(-2, a.getRating());
		assertEquals(2, a.getPrivacy());
		ImagePart b = image(stored, "b.jpg");
		assertEquals("An empty description is none.", "", nonNull(b.getComment()));
		assertEquals(0, b.getRating());
		assertEquals(1, b.getPrivacy());
		ImagePart extra = image(stored, "extra.jpg");
		assertEquals("Read from the file as for a new album.", 40, extra.getWidth());
		assertEquals(30, extra.getHeight());
	}

	public void testValuesOutOfRangeAreIgnoredAndReported() throws Exception {
		Path album = album("Werte", "a.jpg");
		xml(album, "<album xmlns=\"" + NS + "\">"
			+ picture("a.jpg", "<description quality=\"5\" privacy=\"x\" mood=\"happy\">Text</description><frame/>")
			+ "<extra/></album>");

		String line = only(run(false));

		assertTrue(line, line.contains("a.jpg: description mood=\"happy\""));
		assertTrue(line, line.contains("a.jpg: element <frame>"));
		assertTrue(line, line.contains("a.jpg: quality=\"5\""));
		assertTrue(line, line.contains("a.jpg: privacy=\"x\""));
		assertTrue(line, line.contains("album: element <extra>"));
		ImagePart a = image(stored(album), "a.jpg");
		assertEquals("Text", a.getComment());
		assertEquals(0, a.getRating());
		assertEquals(0, a.getPrivacy());
	}

	// --- The rotation. ---

	public void testTheOldRotationLessTheExifOneIsStored() throws Exception {
		Path album = _base.resolve("Gedreht");
		Files.createDirectories(album);
		// Portrait photographs as a camera stores them: landscape pixels and EXIF 6.
		exifJpeg(album.resolve("p6a.jpg"), 300, 200, 6);
		exifJpeg(album.resolve("p6b.jpg"), 300, 200, 6);
		quadrants(album.resolve("plain.jpg"), 300, 200);
		quadrants(album.resolve("left.jpg"), 300, 200);
		quadrants(album.resolve("odd.jpg"), 300, 200);
		quadrants(album.resolve("none.jpg"), 300, 200);
		xml(album, "<album xmlns=\"" + NS + "\">"
			+ picture("p6a.jpg", "<display><transform rotate=\"90\"/></display>")
			+ picture("p6b.jpg", "<display><transform rotate=\"180\"/></display>")
			+ picture("plain.jpg", "<display><transform rotate=\"270\"/></display>")
			+ picture("left.jpg", "<display><transform rotate=\"-90\"/></display>")
			+ picture("odd.jpg", "<display><transform rotate=\"45\"/></display>")
			+ picture("none.jpg", "<display><transform rotate=\"0\"/></display>")
			+ "</album>");

		String line = only(run(false));

		AlbumInfo stored = stored(album);
		ImagePart p6a = image(stored, "p6a.jpg");
		assertEquals("The analysis turns it upright by its EXIF.", 200, p6a.getWidth());
		assertEquals(300, p6a.getHeight());
		assertEquals("The old program's 90 degrees were the EXIF's: no extra turn.", Orientation.IDENTITY,
			p6a.getOrientation());
		assertEquals("A quarter turn more, clockwise: the app's rotR.", Orientation.ROT_R,
			image(stored, "p6b.jpg").getOrientation());
		assertEquals("Three quarters clockwise without EXIF: one quarter counter-clockwise.", Orientation.ROT_L,
			image(stored, "plain.jpg").getOrientation());
		assertEquals("A negative angle of the old program's Java remainder.", Orientation.ROT_L,
			image(stored, "left.jpg").getOrientation());
		assertEquals(Orientation.IDENTITY, image(stored, "none.jpg").getOrientation());
		assertEquals(Orientation.IDENTITY, image(stored, "odd.jpg").getOrientation());
		assertTrue(line, line.contains("1 value(s) ignored (odd.jpg: rotate=\"45\" (no quarter turn))"));
	}

	public void testTheRotationRule() {
		// EXIF codes: 1 upright, 6 a quarter clockwise, 3 half, 8 three quarters.
		int[] codes = { 1, 6, 3, 8 };
		Orientation[] clockwise = { Orientation.IDENTITY, Orientation.ROT_R, Orientation.ROT_180, Orientation.ROT_L };
		for (int c = 0; c < codes.length; c++) {
			for (int degrees = -270; degrees <= 630; degrees += 90) {
				int extra = Math.floorMod(degrees / 90 - c, 4);
				assertEquals("rotate " + degrees + " with EXIF " + codes[c], clockwise[extra],
					Valbum1Import.storedOrientation(degrees, codes[c]));
			}
		}
		for (int mirrored : new int[] { 2, 4, 5, 7 }) {
			assertNull("Mirrored by EXIF " + mirrored, Valbum1Import.storedOrientation(90, mirrored));
		}
	}

	// --- The region. ---

	public void testARegionOnARotatedPictureIsCutToItsSize() throws Exception {
		Path album = _base.resolve("Ausschnitt");
		Files.createDirectories(album);
		quadrants(album.resolve("turned.jpg"), 300, 200);
		exifJpeg(album.resolve("exif.jpg"), 300, 200, 6);
		quadrants(album.resolve("oldest.jpg"), 300, 200);
		quadrants(album.resolve("negative.jpg"), 300, 200);
		quadrants(album.resolve("over.jpg"), 300, 200);
		xml(album, "<album xmlns=\"" + NS + "\">"
			// Shown 200 x 300: the top left quarter of the turned picture.
			+ picture("turned.jpg", "<display><transform rotate=\"90\"/><region x=\"0\" y=\"0\" w=\"100\" h=\"150\" "
				+ "fixed-ratio=\"true\"/></display>")
			// EXIF 6 and turned twice in all: shown 300 x 200, upside down to the stored pixels.
			+ picture("exif.jpg", "<display last-modified=\"1\"><transform rotate=\"180\"/>"
				+ "<region x=\"0\" y=\"0\" w=\"150\" h=\"100\"/></display>")
			+ picture("oldest.jpg", "<display x=\"30\" y=\"20\" w=\"150\" h=\"100\"/>")
			+ picture("negative.jpg", "<display><region x=\"10\" y=\"10\" w=\"-50\" h=\"40\"/></display>")
			+ picture("over.jpg", "<display><region x=\"150\" y=\"100\" w=\"300\" h=\"200\"/></display>")
			+ "</album>");

		String line = only(run(false));

		AlbumInfo stored = stored(album);
		ImagePart turned = image(stored, "turned.jpg");
		assertEquals(Orientation.ROT_R, turned.getOrientation());
		assertCrop(0, 0, 0.5, 0.5, turned.getCrop());
		assertCut(album.resolve("turned.jpg"), turned, 100, 150, BLUE);

		ImagePart exif = image(stored, "exif.jpg");
		assertEquals(Orientation.ROT_R, exif.getOrientation());
		assertCrop(0, 0, 0.5, 0.5, exif.getCrop());
		assertCut(album.resolve("exif.jpg"), exif, 150, 100, YELLOW);

		ImagePart oldest = image(stored, "oldest.jpg");
		assertEquals(Orientation.IDENTITY, oldest.getOrientation());
		assertCrop(0.1, 0.1, 0.5, 0.5, oldest.getCrop());
		assertCut(album.resolve("oldest.jpg"), oldest, 150, 100, null);

		assertNull("A negative width is ignored.", image(stored, "negative.jpg").getCrop());
		assertTrue(line, line.contains(
			"negative.jpg: region x=\"10\" y=\"10\" w=\"-50\" h=\"40\" (no positive width and height)"));

		assertCrop(0.5, 0.5, 0.5, 0.5, image(stored, "over.jpg").getCrop());
		assertTrue(line, line.contains("over.jpg: region x=\"150\" y=\"100\" w=\"300\" h=\"200\" reaches over the "
			+ "picture, clamped"));
	}

	// --- The clock. ---

	public void testAClockAdjustmentMovesTheDateByExactlyThatMuch() throws Exception {
		Path album = album("Uhr", "early.jpg", "plain.jpg");
		FileTime time = FileTime.fromMillis(1_120_000_000_000L);
		Files.setLastModifiedTime(album.resolve("early.jpg"), time);
		Files.setLastModifiedTime(album.resolve("plain.jpg"), time);
		long read = ImageData.analyze(null, album.resolve("early.jpg").toFile()).getDate();
		xml(album, "<album xmlns=\"" + NS + "\">"
			+ picture("early.jpg", "<exif datetime-original=\"2001:01:01 00:00:00\"/>"
				+ "<exif-override clock-adjustment=\"3600000\"/>")
			+ picture("plain.jpg", "<exif-override clock-adjustment=\"-90000\"/>")
			+ "</album>");

		run(false);

		AlbumInfo stored = stored(album);
		assertEquals(read + 3_600_000L, image(stored, "early.jpg").getDate());
		assertEquals(read - 90_000L, image(stored, "plain.jpg").getDate());
	}

	// --- The files. ---

	public void testAnExistingIndexJsonIsKept() throws Exception {
		Path album = album("Ersetzt", "a.jpg");
		byte[] before = "{\"hand\":\"made\"}".getBytes(StandardCharsets.UTF_8);
		Files.write(album.resolve("index.json"), before);
		xml(album, "<album xmlns=\"" + NS + "\"><title>Neu</title>" + picture("a.jpg", "") + "</album>");

		String line = only(run(false));

		assertTrue(line, line.endsWith("index.json replaced (kept as index.json.before-import)"));
		assertTrue(Arrays.equals(before, Files.readAllBytes(album.resolve("index.json.before-import"))));
		assertEquals("Neu", stored(album).getTitle());
		byte[] first = Files.readAllBytes(album.resolve("index.json"));

		// Imported once more: the kept file is never written over.
		Files.move(album.resolve("index.xml.imported"), album.resolve("index.xml"));
		String again = only(run(false));

		assertTrue(again, again.endsWith("index.json replaced (kept as index.json.before-import.1)"));
		assertTrue(Arrays.equals(before, Files.readAllBytes(album.resolve("index.json.before-import"))));
		assertTrue(Arrays.equals(first, Files.readAllBytes(album.resolve("index.json.before-import.1"))));
	}

	public void testIndexXmlIsRenamedAndASecondRunChangesNothing() throws Exception {
		Path album = album("Einmal", "a.jpg");
		String xml = "<album xmlns=\"" + NS + "\"><title>Einmal</title>" + picture("a.jpg", "") + "</album>";
		xml(album, xml);

		run(false);

		assertFalse(Files.exists(album.resolve("index.xml")));
		assertEquals("The content is untouched.", xml,
			new String(Files.readAllBytes(album.resolve("index.xml.imported")), StandardCharsets.UTF_8));
		Map<String, String> after = listing(_base);

		Valbum1Import.Report second = run(false);

		assertEquals(List.of(), second.getLines());
		assertEquals(0, second.getImported());
		assertEquals(after, listing(_base));
	}

	public void testADryRunChangesNoFileAndPrintsTheSameLines() throws Exception {
		Path album = album("Probe", "a.jpg", "b.jpg");
		Files.write(album.resolve("index.json"), "{}".getBytes(StandardCharsets.UTF_8));
		xml(album, "<album xmlns=\"" + NS + "\"><title>Probe</title>"
			+ picture("b.jpg", "<display><transform rotate=\"45\"/></display>") + picture("gone.jpg", "")
			+ "<view name=\"v\"/></album>");
		Path broken = album("Kaputt", "a.jpg");
		xml(broken, "<album xmlns=\"" + NS + "\"><title>");
		Map<String, String> before = listing(_root);

		Valbum1Import.Report dry = run(true);

		assertEquals("Not a byte, not a time.", before, listing(_root));
		assertTrue(dry.getSummary(), dry.getSummary().startsWith("Dry run: would import 1 album(s)"));
		assertEquals(1, dry.getFailed());

		Valbum1Import.Report real = run(false);

		assertEquals(dry.getLines(), real.getLines());
		assertEquals(2, real.getLines().size());
		assertTrue(real.getSummary(), real.getSummary().startsWith("Imported 1 album(s)"));
	}

	public void testNoPhotoIsChangedAndWebAndTheBackupAreLeftAlone() throws Exception {
		Path album = album("Original", "a.jpg", "b.jpg");
		exifJpeg(album.resolve("c.jpg"), 300, 200, 6);
		Files.write(album.resolve("index.json"), "{}".getBytes(StandardCharsets.UTF_8));
		Path web = album.resolve("web");
		Files.createDirectories(web);
		Files.write(web.resolve("index.html"), "<html/>".getBytes(StandardCharsets.UTF_8));
		quadrants(web.resolve("tn_a.jpg"), 20, 10);
		String xml = "<album xmlns=\"" + NS + "\"><title>Original</title>"
			+ picture("c.jpg", "<display><transform rotate=\"180\"/><region x=\"0\" y=\"0\" w=\"10\" h=\"10\"/></display>"
				+ "<description quality=\"1\">x</description>")
			+ picture("a.jpg", "") + "</album>";
		xml(album, xml);
		Files.write(album.resolve("index.xml~"), "<backup/>".getBytes(StandardCharsets.UTF_8));
		Map<String, String> before = listing(_base);

		run(false);

		Map<String, String> after = listing(_base);
		TreeSet<String> gone = new TreeSet<>(before.keySet());
		gone.removeAll(after.keySet());
		TreeSet<String> added = new TreeSet<>(after.keySet());
		added.removeAll(before.keySet());
		assertEquals("Only renamed away.", new TreeSet<>(List.of("Original/index.xml")), gone);
		assertEquals(new TreeSet<>(List.of("Original/index.json.before-import", "Original/index.xml.imported")), added);
		for (Map.Entry<String, String> entry : before.entrySet()) {
			String path = entry.getKey();
			if (path.equals("Original/index.xml") || path.equals("Original/index.json") || path.equals("Original")) {
				continue;
			}
			assertEquals("Untouched: " + path, entry.getValue(), after.get(path));
		}
		assertEquals("Renamed, not rewritten.", before.get("Original/index.xml").replaceFirst("\\|.*\\|", "|"),
			after.get("Original/index.xml.imported").replaceFirst("\\|.*\\|", "|"));
		assertEquals(before.get("Original/index.json").replaceFirst("\\|.*\\|", "|"),
			after.get("Original/index.json.before-import").replaceFirst("\\|.*\\|", "|"));
	}

	// --- Reading. ---

	public void testTheEncodingIsDeclaredOrUtf8OrLatin1() throws Exception {
		Path latin = album("A Latin", "a.jpg");
		Files.write(latin.resolve("index.xml"), ("<album xmlns=\"" + NS + "\"><title>Grüße aus München</title>"
			+ picture("a.jpg", "<description>Äpfel</description>") + "</album>").getBytes(StandardCharsets.ISO_8859_1));
		Path utf8 = album("B Utf8", "a.jpg");
		Files.write(utf8.resolve("index.xml"), ("<album xmlns=\"" + NS + "\"><title>Grüße</title>"
			+ picture("a.jpg", "") + "</album>").getBytes(StandardCharsets.UTF_8));
		Path declared = album("C Declared", "a.jpg");
		Files.write(declared.resolve("index.xml"), ("<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?>\n<album xmlns=\""
			+ NS + "\"><title>Öl</title>" + picture("a.jpg", "") + "</album>").getBytes(StandardCharsets.ISO_8859_1));
		Path broken = album("D Broken", "a.jpg");
		xml(broken, "<album xmlns=\"" + NS + "\"><title>Kaputt</album>");
		Path next = album("E Next", "a.jpg");
		xml(next, "<album xmlns=\"" + NS + "\"><title>Danach</title>" + picture("a.jpg", "") + "</album>");

		Valbum1Import.Report report = run(false);

		assertEquals("Grüße aus München", stored(latin).getTitle());
		assertEquals("Äpfel", image(stored(latin), "a.jpg").getComment());
		assertEquals("Grüße", stored(utf8).getTitle());
		assertEquals("Öl", stored(declared).getTitle());
		assertEquals("Danach", stored(next).getTitle());
		assertFalse(Files.exists(broken.resolve("index.json")));
		assertTrue(Files.exists(broken.resolve("index.xml")));
		assertEquals(4, report.getImported());
		assertEquals(1, report.getFailed());
		String line = report.getLines().get(3);
		assertTrue(line, line.startsWith("D Broken: failed, index.xml cannot be read ("));

		// The job's exit status: a folder failed (the others are done and are not read again).
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		PrintStream saved = System.out;
		System.setOut(new PrintStream(out, true, StandardCharsets.UTF_8));
		int status;
		try {
			status = Main.importValbum1(_base, ".", null, false);
		} finally {
			System.setOut(saved);
		}
		assertEquals(1, status);
		String printed = out.toString(StandardCharsets.UTF_8);
		assertTrue(printed, printed.contains("  D Broken: failed, index.xml cannot be read ("));
	}

	public void testNoFileIsReadThroughAnEntity() throws Exception {
		Path secret = _root.resolve("secret.txt");
		Files.write(secret, "TOP-SECRET-CONTENT".getBytes(StandardCharsets.UTF_8));
		Path album = album("Entity", "a.jpg");
		xml(album, "<?xml version=\"1.0\"?>\n<!DOCTYPE album [<!ENTITY xxe SYSTEM \"" + secret.toUri() + "\">]>\n"
			+ "<album xmlns=\"" + NS + "\"><title>&xxe;</title>" + picture("a.jpg", "<description>&xxe;</description>")
			+ "</album>");

		Valbum1Import.Report report = run(false);

		String line = only(report);
		assertFalse(line, line.contains("TOP-SECRET"));
		assertTrue(line, line.startsWith("Entity: failed, index.xml cannot be read"));
		assertEquals(1, report.getFailed());
		assertFalse(Files.exists(album.resolve("index.json")));
		assertTrue(Files.exists(album.resolve("index.xml")));
	}

	public void testNamesMatchByCaseFirst() throws Exception {
		Path album = album("Namen", "Img_1.jpg", "Pic.jpg", "pic.jpg", "Two.jpg", "two.jpg");
		xml(album, "<album xmlns=\"" + NS + "\">"
			+ picture("img_1.jpg", "<description>Ohne Rücksicht auf Groß und klein</description>")
			+ picture("pic.jpg", "<description>Genau</description>")
			+ picture("TWO.jpg", "<description>Zweideutig</description>")
			+ "</album>");

		String line = only(run(false));

		AlbumInfo stored = stored(album);
		assertEquals("Ohne Rücksicht auf Groß und klein", image(stored, "Img_1.jpg").getComment());
		assertEquals("Genau", image(stored, "pic.jpg").getComment());
		assertEquals("", nonNull(image(stored, "Pic.jpg").getComment()));
		assertEquals("", nonNull(image(stored, "Two.jpg").getComment()));
		assertEquals("", nonNull(image(stored, "two.jpg").getComment()));
		assertTrue(line, line.contains("1 picture(s) missing (TWO.jpg)"));
		assertEquals(Arrays.asList("Img_1.jpg", "pic.jpg"), names(stored).subList(0, 2));
	}

	public void testViewsAndAlbumSettingsLeaveNoTrace() throws Exception {
		Path album = album("Ansichten", "a.jpg", "b.jpg");
		xml(album, "<album xmlns=\"" + NS + "\" includes-subdirectories=\"false\" password=\"geheim-339\" "
			+ "size-limit=\"-1\" allow-download=\"false\"><title>Ansichten</title>"
			+ picture("a.jpg", "<info width=\"40\" height=\"30\" last-modified=\"1\"/>"
				+ "<exif orientation=\"right-side-top\" datetime-original=\"2001:01:01 00:00:00\"/>")
			+ picture("b.jpg", "")
			+ "<view name=\"oeffentlich-339\" minQuality=\"1\" maxPrivacy=\"0\" public=\"true\" crypted=\"false\">"
			+ "<title>Sichttitel-339</title><select><picref id=\"a.jpg\"/></select></view>"
			+ "<view name=\"alt-339\"><select><picref src=\"b.jpg\"/></select></view>"
			+ "</album>");

		String line = only(run(false));

		assertTrue(line, line.contains("2 view(s) dropped"));
		assertTrue(line, line.contains("settings dropped (allow-download, includes-subdirectories, password, size-limit)"));
		assertTrue(line, line.contains("0 value(s) ignored"));
		assertFalse(line, line.contains("geheim"));
		String json = new String(Files.readAllBytes(album.resolve("index.json")), StandardCharsets.UTF_8);
		for (String trace : List.of("339", "geheim", "picref", "minQuality", "maxPrivacy", "crypted", "size-limit",
			"right-side-top")) {
			assertFalse(trace + " in " + json, json.contains(trace));
		}
	}

	public void testWhatIsNoAlbumOfTheFirstVAlbumIsLeftAlone() throws Exception {
		Path empty = _base.resolve("Leer");
		Files.createDirectories(empty);
		xml(empty, "<album xmlns=\"" + NS + "\"><title>Leer</title></album>");
		Path other = album("Fremd", "a.jpg");
		xml(other, "<album xmlns=\"urn:another\"><title>Fremd</title></album>");
		Map<String, String> before = listing(_base);

		Valbum1Import.Report report = run(false);

		assertEquals(List.of("Fremd: left alone, its index.xml is not one of the first VAlbum",
			"Leer: left alone, no photo beside its index.xml"), report.getLines());
		assertEquals(2, report.getSkipped());
		assertEquals(0, report.getFailed());
		assertEquals(before, listing(_base));
	}

	public void testAFolderOutsideTheLibraryIsRefused() throws Exception {
		Files.createDirectories(_root.resolve("outside"));
		try {
			Valbum1Import.run(_base, _root.resolve("outside").toString(), null, false);
			fail("Refused.");
		} catch (Valbum1Import.Refused expected) {
			assertTrue(expected.getMessage(), expected.getMessage().contains("does not lie below the base folder"));
		}
	}

	// --- Served. ---

	public void testTheAlbumOpensThroughTheServletAndIsFound() throws Exception {
		Path album = album("Bodensee", "a.jpg", "b.jpg");
		quadrants(album.resolve("c.jpg"), 300, 200);
		xml(album, "<album xmlns=\"" + NS + "\"><title>Am See</title><subtitle>2005</subtitle>"
			+ picture("c.jpg", "<display><transform rotate=\"90\"/><region x=\"0\" y=\"0\" w=\"100\" h=\"150\"/>"
				+ "</display><description quality=\"1\" privacy=\"1\">Sonnenuntergang über dem Wasser</description>")
			+ picture("b.jpg", "<description quality=\"-1\">Möwe</description>")
			+ "</album>");

		run(false);
		AlbumInfo stored = stored(album);

		ImageServlet servlet = new ImageServlet(_base.toFile(), new AuthService(AuthMode.OFF, _base));
		servlet.init();
		try {
			Map<String, String> parameters = new HashMap<>();
			parameters.put("type", "json");
			FakeResponse response = new FakeResponse();
			servlet.doGet(TestImageServletPut.request("/Bodensee/", null, new byte[0], new HashMap<>(), parameters),
				response.response());
			assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
			AlbumInfo served =
				(AlbumInfo) Resource.readResource(new JsonReader(new ReaderAdapter(new StringReader(response.body()))));
			assertEquals("Am See", served.getTitle());
			assertEquals("2005", served.getSubTitle());
			assertEquals(names(stored), names(served));
			for (String name : List.of("a.jpg", "b.jpg", "c.jpg")) {
				ImagePart one = image(stored, name);
				ImagePart two = image(served, name);
				assertEquals(name, one.getComment(), two.getComment());
				assertEquals(name, one.getRating(), two.getRating());
				assertEquals(name, one.getPrivacy(), two.getPrivacy());
				assertEquals(name, one.getOrientation(), two.getOrientation());
				assertEquals(name, one.getDate(), two.getDate());
			}
			assertEquals(Orientation.ROT_R, image(served, "c.jpg").getOrientation());
			assertCrop(0, 0, 0.5, 0.5, image(served, "c.jpg").getCrop());

			SearchIndex index = servlet.searchIndex();
			index.build();
			List<PhotoSearch.Match> found = index.find(new PathInfo(_base),
				SearchQuery.create().setVersion(1).setRoot(SearchAnd.create()
					.setCriteria(new ArrayList<>(List.of(SearchText.create().setText("sonnenuntergang"))))),
				null, SearchIndex.Visibility.ALL);
			assertEquals(1, found.size());
			assertEquals("c.jpg", found.get(0)._name);
		} finally {
			servlet.destroy();
		}
	}

	// --- The job. ---

	public void testTheJobIsListed() throws Exception {
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		Jobs.list(new PrintStream(out, true, StandardCharsets.UTF_8));
		String listing = out.toString(StandardCharsets.UTF_8);
		assertTrue(listing, listing.contains("\njob\timport-valbum1\t--import-valbum1\tFOLDER\tTake over titles, order, "
			+ "descriptions, ratings, privacy, rotations and crops from the index.xml files of the first VAlbum.\t"));
		assertTrue(listing, listing.contains("\noption\timport-valbum1\t--dry-run\t--dry-run\t\tPrint the same report "
			+ "and touch nothing\n"));
		List<String> names = Jobs.ALL.stream().map(Jobs.Job::name).toList();
		assertTrue("Before the jobs for libraries from before spaces.",
			names.indexOf("import-valbum1") < names.indexOf("migrate-to-user"));
	}

	// --- Helpers. ---

	private Valbum1Import.Report run(boolean dryRun) throws Exception {
		return Valbum1Import.run(_base, ".", null, dryRun);
	}

	private static String only(Valbum1Import.Report report) {
		assertEquals(report.getLines().toString(), 1, report.getLines().size());
		return report.getLines().get(0);
	}

	private static String picture(String src, String inner) {
		return "\n  <picture src=\"" + src + "\">" + inner + "</picture>\n";
	}

	private static void xml(Path album, String content) throws Exception {
		Files.write(album.resolve("index.xml"), content.getBytes(StandardCharsets.UTF_8));
	}

	/** A folder of the library holding small generated JPEGs of the given names. */
	private Path album(String name, String... files) throws Exception {
		Path result = _base.resolve(name);
		Files.createDirectories(result);
		for (String file : files) {
			quadrants(result.resolve(file), 40, 30);
		}
		return result;
	}

	/** A JPEG of the four coloured quarters of its stored pixels. */
	private static void quadrants(Path file, int width, int height) throws Exception {
		BufferedImage image = new BufferedImage(width, height, BufferedImage.TYPE_INT_RGB);
		Graphics2D g = image.createGraphics();
		g.setColor(RED);
		g.fillRect(0, 0, width / 2, height / 2);
		g.setColor(GREEN);
		g.fillRect(width / 2, 0, width - width / 2, height / 2);
		g.setColor(BLUE);
		g.fillRect(0, height / 2, width / 2, height - height / 2);
		g.setColor(YELLOW);
		g.fillRect(width / 2, height / 2, width - width / 2, height - height / 2);
		g.dispose();
		assertTrue(ImageIO.write(image, "jpg", file.toFile()));
	}

	/** {@link #quadrants(Path, int, int)} carrying the given EXIF orientation. */
	private void exifJpeg(Path file, int width, int height, int code) throws Exception {
		Path plain = _root.resolve("plain-" + file.getFileName());
		quadrants(plain, width, height);
		Exif.writeOrientation(plain.toFile(), file.toFile(), code);
		Files.delete(plain);
	}

	private static AlbumInfo stored(Path album) throws Exception {
		String json = new String(Files.readAllBytes(album.resolve("index.json")), StandardCharsets.UTF_8);
		return (AlbumInfo) Resource.readResource(new JsonReader(new ReaderAdapter(new StringReader(json))));
	}

	private static String nonNull(String value) {
		return value == null ? "" : value;
	}

	private static List<String> names(AlbumInfo album) {
		List<String> result = new ArrayList<>();
		for (AlbumPart part : album.getParts()) {
			result.add(((ImagePart) part).getName());
		}
		return result;
	}

	private static ImagePart image(AlbumInfo album, String name) {
		ImagePart result = Crops.findImage(album, name);
		assertNotNull(name, result);
		return result;
	}

	private static void assertCrop(double x, double y, double w, double h, Crop crop) {
		assertNotNull(crop);
		assertEquals(x, crop.getX(), 1e-9);
		assertEquals(y, crop.getY(), 1e-9);
		assertEquals(w, crop.getW(), 1e-9);
		assertEquals(h, crop.getH(), 1e-9);
	}

	/**
	 * Renders the stored crop of the given part through the server's own cut and checks that the
	 * picture shown (the cut turned by the stored orientation) is the old region's size in pixels
	 * and, where given, of the given colour.
	 */
	private static void assertCut(Path file, ImagePart part, int width, int height, Color color) throws Exception {
		double[] region = Crops.renditionRegion(part);
		assertNotNull(region);
		BufferedImage cut = ImageIO.read(PreviewCache.createPreview(file.toFile(), region));
		assertNotNull(cut);
		Orientation orientation = part.getOrientation();
		assertEquals(file + " shown width", width, Orientations.width(orientation, cut.getWidth(), cut.getHeight()), 1);
		assertEquals(file + " shown height", height, Orientations.height(orientation, cut.getWidth(), cut.getHeight()),
			1);
		if (color != null) {
			Color actual = new Color(cut.getRGB(cut.getWidth() / 2, cut.getHeight() / 2));
			assertTrue(file + ": " + actual + " instead of " + color,
				Math.abs(actual.getRed() - color.getRed()) < 60 && Math.abs(actual.getGreen() - color.getGreen()) < 60
					&& Math.abs(actual.getBlue() - color.getBlue()) < 60);
		}
	}

	/** Every file and folder below the given one: its size, modification time and content hash. */
	private static Map<String, String> listing(Path root) throws Exception {
		Map<String, String> result = new TreeMap<>();
		try (Stream<Path> files = Files.walk(root)) {
			for (Path file : (Iterable<Path>) files::iterator) {
				if (file.equals(root)) {
					continue;
				}
				String key = root.relativize(file).toString().replace(File.separatorChar, '/');
				if (Files.isDirectory(file)) {
					result.put(key, "dir|" + Files.getLastModifiedTime(file).toMillis() + "|");
				} else {
					result.put(key, Files.size(file) + "|" + Files.getLastModifiedTime(file).toMillis() + "|"
						+ HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(file))));
				}
			}
		}
		return result;
	}
}
