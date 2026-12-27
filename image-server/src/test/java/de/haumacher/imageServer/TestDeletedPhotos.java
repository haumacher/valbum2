/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.AuthMode;
import de.haumacher.imageServer.auth.AuthService;
import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.imageServer.shared.model.ContentHash;
import de.haumacher.imageServer.shared.model.PresentFile;
import de.haumacher.imageServer.shared.model.UploadCheckResult;
import de.haumacher.imageServer.upload.DeletedPhotos;
import de.haumacher.imageServer.upload.HashCache;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import jakarta.servlet.http.HttpServletResponse;
import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import javax.imageio.ImageIO;
import junit.framework.TestCase;

/**
 * A photograph deleted from the library is answered as deleted to the upload check, so that the
 * camera-roll sync does not bring it back, see issue #352: however it was deleted, after a restart,
 * and only while the library does not hold it.
 */
@SuppressWarnings("javadoc")
public class TestDeletedPhotos extends TestCase {

	private static final String BOUNDARY = "xxBOUNDARYxx";

	private Path _base;

	private ImageServlet _servlet;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_base = Files.createTempDirectory("valbum-deleted");
		Files.createDirectories(_base.resolve("Inbox"));
		Files.createDirectories(_base.resolve("Trip"));
		start();
	}

	@Override
	protected void tearDown() throws Exception {
		_servlet.destroy();
		try (Stream<Path> files = Files.walk(_base)) {
			files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
		}
		super.tearDown();
	}

	public void testAPurgedPhotoIsDeletedAndStaysSoAfterARestart() throws Exception {
		byte[] photo = jpeg(Color.RED);
		String hash = upload("Trip", "a.jpg", photo);
		upload("Trip", "b.jpg", jpeg(Color.BLUE));
		trashed("Trip", "a.jpg", "b.jpg");
		assertPresent("In the album's trash it is still held.", hash);

		action("/Trip/", "purge", "");

		assertDeleted(hash);
		restart();
		assertDeleted(hash);
	}

	public void testAPhotoMovedToTheTrashOfTheSpaceIsDeleted() throws Exception {
		String hash = upload("Trip", "a.jpg", jpeg(Color.RED));
		String kept = upload("Trip", "b.jpg", jpeg(Color.BLUE));

		action("/Trip/", "delete", "{\"names\":[{\"name\":\"a.jpg\"}]}");

		assertDeleted(hash);
		assertPresent("Nothing else is deleted.", kept);
	}

	public void testEveryPhotoOfADeletedFolderTreeIsDeleted() throws Exception {
		Files.createDirectories(_base.resolve("Year/Inner"));
		String outer = upload("Year", "a.jpg", jpeg(Color.RED));
		String inner = upload("Year/Inner", "b.jpg", jpeg(Color.BLUE));

		action("/", "delete", "{\"names\":[{\"name\":\"Year\"}]}");

		assertDeleted(outer);
		assertDeleted(inner);
		// The owner empties the trash by hand.
		remove(trash());
		restart();
		assertDeleted(outer);
		assertDeleted(inner);
	}

	/** An upload by hand goes through; deleted once more, the photograph is deleted again. */
	public void testAnUploadByHandBringsItBack() throws Exception {
		byte[] photo = jpeg(Color.RED);
		String hash = upload("Trip", "a.jpg", photo);
		action("/Trip/", "delete", "{\"names\":[{\"name\":\"a.jpg\"}]}");
		assertDeleted(hash);

		upload("Trip", "a.jpg", photo);
		assertPresent("Present wins.", hash);

		action("/Trip/", "delete", "{\"names\":[{\"name\":\"a.jpg\"}]}");
		assertDeleted(hash);
	}

	/** One copy of two deleted: the library still holds the photograph. */
	public void testAPhotoHeldElsewhereIsPresent() throws Exception {
		byte[] photo = jpeg(Color.RED);
		String hash = upload("Trip", "a.jpg", photo);
		upload("Inbox", "a.jpg", photo);

		action("/Trip/", "delete", "{\"names\":[{\"name\":\"a.jpg\"}]}");

		assertPresent("The inbox holds it.", hash);
	}

	/** A space of a build before #352: what lies in its trash is taken over; what is unknown is not deleted. */
	public void testTheTrashOfTheBuildBeforeIsTakenOver() throws Exception {
		String hash = upload("Trip", "a.jpg", jpeg(Color.RED));
		action("/Trip/", "delete", "{\"names\":[{\"name\":\"a.jpg\"}]}");
		_servlet.destroy();
		Files.delete(file());
		start();

		assertDeleted(hash);
		assertTrue("Kept from now on.", Files.isRegularFile(file()));
		String never = HashCache.sha256(write("never.bin", new byte[] { 1 }).toFile());
		UploadCheckResult result = check(never);
		assertTrue(result.getPresent().isEmpty());
		assertTrue(result.getDeleted().isEmpty());
	}

	/** The format as this build writes it, with what a later one may add. */
	public void testTheFileFormat() throws Exception {
		String hash = "ab".repeat(32);
		Files.createDirectories(file().getParent());
		Files.writeString(file(), "{\"version\":1,\"later\":{\"x\":[1]},\"hashes\":[\"" + hash + "\"]}");

		assertDeleted(hash);
	}

	/** A file that cannot be read is never written over. */
	public void testADamagedFileIsKept() throws Exception {
		Files.createDirectories(file().getParent());
		Files.writeString(file(), "{\"version\":1,\"hashes\":[\"ab");

		String hash = upload("Trip", "a.jpg", jpeg(Color.RED));
		action("/Trip/", "delete", "{\"names\":[{\"name\":\"a.jpg\"}]}");

		assertDeleted(hash);
		assertEquals("{\"version\":1,\"hashes\":[\"ab", Files.readString(file()));
	}

	public void testASpaceThatDeletedNothingHasNoFile() throws Exception {
		upload("Trip", "a.jpg", jpeg(Color.RED));
		assertTrue(check("ab".repeat(32)).getDeleted().isEmpty());
		assertFalse(Files.exists(file()));
	}

	// --- Helpers. ---

	private Path file() {
		return _base.resolve(UserStore.DIRECTORY_NAME).resolve(DeletedPhotos.FILE_NAME);
	}

	private Path trash() {
		return DeleteService.trashFolder(_base).toPath();
	}

	private void start() throws Exception {
		_servlet = new ImageServlet(_base.toFile(), new AuthService(AuthMode.OFF, _base));
		_servlet.init();
	}

	private void restart() throws Exception {
		_servlet.destroy();
		start();
	}

	private void assertDeleted(String hash) throws Exception {
		UploadCheckResult result = check(hash);
		assertEquals("Not present.", List.of(),
			result.getPresent().stream().map(PresentFile::getName).collect(Collectors.toList()));
		assertEquals("Deleted.", List.of(hash),
			result.getDeleted().stream().map(ContentHash::getHash).collect(Collectors.toList()));
	}

	private void assertPresent(String message, String hash) throws Exception {
		UploadCheckResult result = check(hash);
		assertEquals(message, 1, result.getPresent().size());
		assertEquals(message, 0, result.getDeleted().size());
	}

	/** What the camera-roll sync asks the inbox. */
	private UploadCheckResult check(String hash) throws Exception {
		_servlet.index().indexNow();
		return UploadCheckResult.readUploadCheckResult(new JsonReader(new ReaderAdapter(
			new StringReader(action("/Inbox/", "check", "{\"hashes\":[{\"hash\":\"" + hash + "\"}]}")))));
	}

	private String action(String path, String action, String body) throws Exception {
		return post(path, "application/json", body.getBytes(StandardCharsets.UTF_8), Map.of("action", action));
	}

	/** Uploads as the app does; answers the hash of the contents. */
	private String upload(String folder, String name, byte[] contents) throws Exception {
		ByteArrayOutputStream body = new ByteArrayOutputStream();
		body.write(("--" + BOUNDARY + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"" + name
			+ "\"\r\nContent-Type: image/jpeg\r\n\r\n").getBytes(StandardCharsets.UTF_8));
		body.write(contents);
		body.write(("\r\n--" + BOUNDARY + "--\r\n").getBytes(StandardCharsets.UTF_8));
		String type = "multipart/form-data; boundary=" + BOUNDARY;
		FakeResponse response = new FakeResponse();
		_servlet.doPut(TestImageServletPut.request("/" + folder + "/", type, body.toByteArray(),
			Map.of("Content-Type", type), new HashMap<>()), response.response());
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		assertTrue(Files.isRegularFile(_base.resolve(folder).resolve(name)));
		return HashCache.sha256(_base.resolve(folder).resolve(name).toFile());
	}

	private String post(String path, String type, byte[] body, Map<String, String> parameters) throws Exception {
		FakeResponse response = new FakeResponse();
		_servlet.doPost(TestImageServletPut.request(path, type, body, Map.of("Content-Type", type),
			new HashMap<>(parameters)), response.response());
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		return response.body();
	}

	/** Rates the given photographs of the folder as trash. */
	private void trashed(String folder, String... names) throws Exception {
		List<String> parts = new ArrayList<>();
		for (String name : names) {
			parts.add("[\"ImagePart\",{\"name\":\"" + name + "\",\"kind\":\"IMAGE\",\"width\":8,\"height\":6,\"rating\":-2}]");
		}
		Files.writeString(_base.resolve(folder).resolve("index.json"),
			"[\"AlbumInfo\",{\"title\":\"Trip\",\"parts\":[" + String.join(",", parts) + "]}]");
		restart();
	}

	private Path write(String name, byte[] contents) throws Exception {
		return Files.write(_base.resolve(name), contents);
	}

	private static void remove(Path root) throws Exception {
		try (Stream<Path> files = Files.walk(root)) {
			for (Path path : files.sorted(Comparator.reverseOrder()).collect(Collectors.toList())) {
				Files.delete(path);
			}
		}
	}

	private static byte[] jpeg(Color color) throws Exception {
		BufferedImage image = new BufferedImage(8, 6, BufferedImage.TYPE_INT_RGB);
		Graphics2D graphics = image.createGraphics();
		graphics.setColor(color);
		graphics.fillRect(0, 0, 8, 6);
		graphics.dispose();
		ByteArrayOutputStream buffer = new ByteArrayOutputStream();
		ImageIO.write(image, "jpg", buffer);
		return buffer.toByteArray();
	}
}
