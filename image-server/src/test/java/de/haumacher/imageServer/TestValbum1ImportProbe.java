/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.stream.Stream;
import javax.imageio.ImageIO;
import junit.framework.TestCase;

/**
 * Probe of issue #339: the import of the first VAlbum's albums where a picture's name points out
 * of its folder, where an album lies inside an album, where the index.json replaced is itself an
 * old form, and where the file starts with a byte order mark.
 */
@SuppressWarnings("javadoc")
public class TestValbum1ImportProbe extends TestCase {

	private static final String NS = "http://www.haumacher.de/valbum";

	private Path _root;

	private Path _base;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_root = Files.createTempDirectory("valbum1-import-probe");
		_base = Files.createDirectories(_root.resolve("library"));
	}

	@Override
	protected void tearDown() throws Exception {
		try (Stream<Path> files = Files.walk(_root)) {
			files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
		}
		super.tearDown();
	}

	public void testAPictureNamedOutOfItsFolderIsNoPictureOfTheAlbum() throws Exception {
		Path album = album("Album", "a.jpg");
		Path other = album("Other", "x.jpg");
		Path sub = Files.createDirectories(album.resolve("sub"));
		jpeg(sub.resolve("y.jpg"));
		byte[] x = Files.readAllBytes(other.resolve("x.jpg"));
		xml(album, "<album xmlns=\"" + NS + "\"><title>T</title>" + picture("../Other/x.jpg", "Elsewhere")
			+ picture("sub/y.jpg", "Below") + picture("a.jpg", "Here") + "</album>");

		Valbum1Import.Report report = Valbum1Import.run(_base, ".", null, false);

		AlbumInfo stored = stored(album);
		assertEquals("Only what lies in the folder itself.", Arrays.asList("a.jpg"), names(stored));
		assertEquals("Here", ((ImagePart) stored.getParts().get(0)).getComment());
		assertTrue(report.getLines().toString(), report.getLines().toString().contains("2 picture(s) missing"));
		assertFalse("Nothing is written beside a photo named from elsewhere.", Files.exists(other.resolve("index.json")));
		assertTrue(Arrays.equals(x, Files.readAllBytes(other.resolve("x.jpg"))));
		assertFalse(Files.exists(sub.resolve("index.json")));
	}

	public void testAnAlbumInsideAnAlbumIsImportedForItself() throws Exception {
		Path outer = album("Outer", "o.jpg");
		Path inner = Files.createDirectories(outer.resolve("Inner"));
		jpeg(inner.resolve("i.jpg"));
		xml(outer, "<album xmlns=\"" + NS + "\"><title>Outside</title>" + picture("o.jpg", "O") + "</album>");
		xml(inner, "<album xmlns=\"" + NS + "\"><title>Inside</title>" + picture("i.jpg", "I") + "</album>");

		Valbum1Import.Report report = Valbum1Import.run(_base, ".", null, false);

		assertEquals(2, report.getImported());
		assertEquals("Outside", stored(outer).getTitle());
		assertEquals(Arrays.asList("o.jpg"), names(stored(outer)));
		assertEquals("Inside", stored(inner).getTitle());
		assertEquals(Arrays.asList("i.jpg"), names(stored(inner)));
	}

	public void testAnIndexJsonOfAnOldFormIsKeptAsItWas() throws Exception {
		Path album = album("Album", "a.jpg");
		byte[] old = "{\"images\":[{\"name\":\"a.jpg\",\"orientation\":\"NORMAL\",\"crop\":null}]}"
			.getBytes(StandardCharsets.UTF_8);
		Files.write(album.resolve("index.json"), old);
		xml(album, "<album xmlns=\"" + NS + "\"><title>T</title>" + picture("a.jpg", "Here") + "</album>");

		Valbum1Import.run(_base, ".", null, false);

		assertTrue(Arrays.equals(old, Files.readAllBytes(album.resolve("index.json.before-import"))));
		assertEquals("Here", ((ImagePart) stored(album).getParts().get(0)).getComment());
	}

	public void testAByteOrderMarkIsNoPartOfTheFile() throws Exception {
		Path album = album("Album", "a.jpg");
		byte[] text = ("<album xmlns=\"" + NS + "\"><title>Österreich</title>" + picture("a.jpg", "Grüße") + "</album>")
			.getBytes(StandardCharsets.UTF_8);
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		out.write(new byte[] { (byte) 0xEF, (byte) 0xBB, (byte) 0xBF });
		out.write(text);
		Files.write(album.resolve("index.xml"), out.toByteArray());

		Valbum1Import.Report report = Valbum1Import.run(_base, ".", null, false);

		assertEquals(report.getLines().toString(), 0, report.getFailed());
		assertEquals("Österreich", stored(album).getTitle());
		assertEquals("Grüße", ((ImagePart) stored(album).getParts().get(0)).getComment());
	}

	private static String picture(String src, String text) {
		return "<picture src=\"" + src + "\"><description>" + text + "</description></picture>";
	}

	private static void xml(Path album, String content) throws Exception {
		Files.write(album.resolve("index.xml"), content.getBytes(StandardCharsets.UTF_8));
	}

	private Path album(String name, String... files) throws Exception {
		Path result = Files.createDirectories(_base.resolve(name));
		for (String file : files) {
			jpeg(result.resolve(file));
		}
		return result;
	}

	private static void jpeg(Path file) throws Exception {
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		ImageIO.write(new BufferedImage(40, 30, BufferedImage.TYPE_INT_RGB), "jpg", out);
		Files.write(file, out.toByteArray());
	}

	private static AlbumInfo stored(Path album) throws Exception {
		String json = new String(Files.readAllBytes(album.resolve("index.json")), StandardCharsets.UTF_8);
		return (AlbumInfo) Resource.readResource(new JsonReader(new ReaderAdapter(new StringReader(json))));
	}

	private static List<String> names(AlbumInfo album) {
		List<String> result = new ArrayList<>();
		for (AlbumPart part : album.getParts()) {
			result.add(((ImagePart) part).getName());
		}
		return result;
	}
}
