/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.cache.ImageData;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.ImageGroup;
import de.haumacher.imageServer.shared.model.ImageKind;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.ReanalyzeResult;
import jakarta.servlet.http.HttpServletResponse;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import test.de.haumacher.valbum.GenerateTestAlbum;

/**
 * "Fotodetails erneut einlesen" corrects the stored size of a video, see issue #334.
 *
 * <p>
 * A video described before the server read the rotation of its track keeps the size of the stored
 * raster &mdash; landscape &mdash; while its poster is upright, so the app lays it into a landscape
 * tile with black bars. Re-reading corrects the width and height of exactly such a video and of
 * nothing else.
 * </p>
 *
 * <p>
 * The portrait mp4 is the tiny generated video of {@link GenerateTestAlbum#recordTinyVideo(File)}
 * (160 &times; 120) with the track matrix of a quarter turn written into its <code>tkhd</code>, as
 * a phone held upright writes it; the portrait QuickTime movie is <code>rotated.mov</code> of issue
 * #189 (raster 96 &times; 64, shown 64 &times; 96).
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
@SuppressWarnings("javadoc")
public class TestReanalyzeVideoSize extends ShareTestCase {

	private static final String TRIP = "Travel/2019/2019-06-01 Trip";

	private static final File VIDEO_FIXTURES = new File("src/test/fixtures/video");

	/** A date the author corrected by hand, which no file says. */
	private static final long CORRECTED = 1_000_000_000_000L;

	/** Details a video carries already, so that only its size is in question. */
	private static final String DETAILS = "\"camera\":\"Own label\",\"location\":{\"latitude\":1.5,\"longitude\":2.5},"
		+ "\"date\":" + CORRECTED + ",\"comment\":\"Kept\",\"rating\":1";

	public void testAPortraitMp4StoredLandscapeIsCorrected() throws Exception {
		File clip = portraitMp4(file(TRIP, "clip.mp4"));
		album(TRIP, video("clip.mp4", "VIDEO", 160, 120, DETAILS));

		// The report: the file says portrait, the album is served landscape.
		ImageData analysed = ImageData.analyze(AlbumInfo.create(), clip);
		assertEquals(ImageKind.VIDEO, analysed.getKind());
		assertEquals(120, analysed.getWidth());
		assertEquals(160, analysed.getHeight());
		ImagePart before = image(served(), "clip.mp4");
		assertEquals(160, before.getWidth());
		assertEquals(120, before.getHeight());

		byte[] original = Files.readAllBytes(clip.toPath());
		long originalStamp = Files.getLastModifiedTime(clip.toPath()).toMillis();

		ReanalyzeResult result = reanalyze();

		assertEquals(1, result.getFilled());
		assertEquals(1, result.getAlbums());
		assertEquals(0, result.getDatesCorrected());

		ImagePart written = image(sidecarOnDisk(TRIP), "clip.mp4");
		assertEquals(120, written.getWidth());
		assertEquals(160, written.getHeight());
		assertEquals("Own label", written.getCamera());
		assertEquals(1.5, written.getLocation().getLatitude(), 1e-9);
		assertEquals(2.5, written.getLocation().getLongitude(), 1e-9);
		assertEquals(CORRECTED, written.getDate());
		assertEquals("Kept", written.getComment());
		assertEquals(1, written.getRating());
		assertEquals(ImageKind.VIDEO, written.getKind());

		assertTrue("The original is never touched.", Arrays.equals(original, Files.readAllBytes(clip.toPath())));
		assertEquals(originalStamp, Files.getLastModifiedTime(clip.toPath()).toMillis());
	}

	public void testAPortraitQuickTimeMovieStoredLandscapeIsCorrected() throws Exception {
		Files.copy(new File(VIDEO_FIXTURES, "rotated.mov").toPath(), file(TRIP, "rotated.mov").toPath());
		album(TRIP, video("rotated.mov", "QUICKTIME", 96, 64, DETAILS));

		ReanalyzeResult result = reanalyze();

		assertEquals(1, result.getFilled());
		ImagePart written = image(sidecarOnDisk(TRIP), "rotated.mov");
		assertEquals(64, written.getWidth());
		assertEquals(96, written.getHeight());
		assertEquals(ImageKind.QUICKTIME, written.getKind());
	}

	public void testTheAlbumIsServedCorrectedWithoutARestart() throws Exception {
		portraitMp4(file(TRIP, "clip.mp4"));
		album(TRIP, video("clip.mp4", "VIDEO", 160, 120, DETAILS));
		// Read: the old sidecar loads, and the album is cached.
		assertEquals(160, image(served(), "clip.mp4").getWidth());

		reanalyze();

		ImagePart again = image(served(), "clip.mp4");
		assertEquals(120, again.getWidth());
		assertEquals(160, again.getHeight());
		assertEquals("Own label", again.getCamera());
	}

	public void testAVideoWhoseSizeIsRightIsUntouched() throws Exception {
		portraitMp4(file(TRIP, "clip.mp4"));
		album(TRIP, video("clip.mp4", "VIDEO", 120, 160, DETAILS));

		assertNothingWritten(0);
	}

	public void testAVideoTheAuthorTurnedIsUntouched() throws Exception {
		portraitMp4(file(TRIP, "clip.mp4"));
		album(TRIP, video("clip.mp4", "VIDEO", 160, 120, DETAILS + ",\"orientation\":\"ROT_R\""));

		assertNothingWritten(0);
		assertEquals(160, image(sidecarOnDisk(TRIP), "clip.mp4").getWidth());
	}

	public void testAPhotographWithAnotherSizeIsUntouched() throws Exception {
		// The file is 40 x 30.
		TestGeoLocation.writeJpeg(file(TRIP, "north.jpg"), null);
		album(TRIP, "[\"ImagePart\",{\"name\":\"north.jpg\",\"kind\":\"IMAGE\",\"width\":400,\"height\":300,"
			+ DETAILS + "}]");

		assertNothingWritten(0);
		assertEquals(400, image(sidecarOnDisk(TRIP), "north.jpg").getWidth());
	}

	public void testAVideoThatCannotBeReadIsUntouchedAndTheRunGoesOn() throws Exception {
		Files.write(file(TRIP, "broken.mp4").toPath(), "not a video at all".getBytes(StandardCharsets.US_ASCII));
		portraitMp4(file(TRIP, "clip.mp4"));
		album(TRIP, video("broken.mp4", "VIDEO", 160, 120, DETAILS) + "," + video("clip.mp4", "VIDEO", 160, 120,
			DETAILS));

		ReanalyzeResult result = reanalyze();

		assertEquals(1, result.getFilled());
		AlbumInfo written = sidecarOnDisk(TRIP);
		ImagePart broken = image(written, "broken.mp4");
		assertEquals(160, broken.getWidth());
		assertEquals(120, broken.getHeight());
		ImagePart clip = image(written, "clip.mp4");
		assertEquals(120, clip.getWidth());
		assertEquals(160, clip.getHeight());
	}

	public void testASecondRunChangesNothing() throws Exception {
		portraitMp4(file(TRIP, "clip.mp4"));
		album(TRIP, video("clip.mp4", "VIDEO", 160, 120, DETAILS));
		assertEquals(1, reanalyze().getFilled());

		restartServer();
		assertNothingWritten(0);
		assertEquals(120, image(sidecarOnDisk(TRIP), "clip.mp4").getWidth());
	}

	public void testAVideoInAGroupIsCorrected() throws Exception {
		portraitMp4(file(TRIP, "clip.mp4"));
		TestGeoLocation.writeJpeg(file(TRIP, "north.jpg"), null);
		album(TRIP, "[\"ImageGroup\",{\"representative\":0,\"images\":[{\"name\":\"north.jpg\",\"kind\":\"IMAGE\","
			+ "\"width\":40,\"height\":30," + DETAILS + "},{\"name\":\"clip.mp4\",\"kind\":\"VIDEO\",\"width\":160,"
			+ "\"height\":120," + DETAILS + "}]}]");

		ReanalyzeResult result = reanalyze();

		assertEquals(1, result.getFilled());
		AlbumInfo written = sidecarOnDisk(TRIP);
		assertTrue("The group stays a group.", written.getParts().get(0) instanceof ImageGroup);
		assertEquals(120, image(written, "clip.mp4").getWidth());
		assertEquals(160, image(written, "clip.mp4").getHeight());
	}

	/** A part whose camera is filled and whose size is corrected counts once. */
	public void testAPartFilledAndResizedCountsOnce() throws Exception {
		// The iPhone fixture names its camera; its raster is 96 x 64, unturned.
		Files.copy(new File(VIDEO_FIXTURES, "apple.mov").toPath(), file(TRIP, "apple.mov").toPath());
		album(TRIP, video("apple.mov", "QUICKTIME", 64, 96, "\"date\":" + CORRECTED));

		ReanalyzeResult result = reanalyze();

		assertEquals(1, result.getFilled());
		ImagePart written = image(sidecarOnDisk(TRIP), "apple.mov");
		assertEquals(96, written.getWidth());
		assertEquals(64, written.getHeight());
		assertEquals("Apple iPhone 15", written.getCamera());
		assertEquals(CORRECTED, written.getDate());
	}

	// --- Helpers. ---

	/** Runs the re-reading and checks that it wrote nothing and counted the given number. */
	private void assertNothingWritten(int filled) throws Exception {
		Path sidecar = _base.resolve(TRIP).resolve("index.json");
		byte[] before = Files.readAllBytes(sidecar);
		long stamp = Files.getLastModifiedTime(sidecar).toMillis();

		ReanalyzeResult result = reanalyze();

		assertEquals(filled, result.getFilled());
		assertEquals(0, result.getAlbums());
		assertTrue("The sidecar is not rewritten.", Arrays.equals(before, Files.readAllBytes(sidecar)));
		assertEquals(stamp, Files.getLastModifiedTime(sidecar).toMillis());
	}

	/**
	 * Records the tiny mp4 into the given file and turns its track a quarter by its
	 * <code>tkhd</code> matrix, as a phone held upright records: the raster stays 160 &times; 120,
	 * the video is shown 120 &times; 160.
	 */
	static File portraitMp4(File target) throws Exception {
		Files.createDirectories(target.toPath().getParent());
		GenerateTestAlbum.recordTinyVideo(target);
		byte[] bytes = Files.readAllBytes(target.toPath());
		int tkhd = indexOf(bytes, "tkhd".getBytes(StandardCharsets.US_ASCII));
		assertTrue("No track header in the recorded video.", tkhd > 0);
		int version = bytes[tkhd + 4] & 0xFF;
		// Behind type, version/flags, the times, track id, reserved, duration, reserved, layer,
		// alternate group, volume and reserved.
		int matrix = tkhd + 4 + 4 + (version == 1 ? 32 : 20) + 8 + 8;
		int[] quarter = { 0, 0x00010000, 0, -0x00010000, 0, 0, 0, 0, 0x40000000 };
		for (int n = 0; n < quarter.length; n++) {
			int value = quarter[n];
			int at = matrix + 4 * n;
			bytes[at] = (byte) (value >> 24);
			bytes[at + 1] = (byte) (value >> 16);
			bytes[at + 2] = (byte) (value >> 8);
			bytes[at + 3] = (byte) value;
		}
		Files.write(target.toPath(), bytes);
		return target;
	}

	private static int indexOf(byte[] bytes, byte[] pattern) {
		outer: for (int n = 0; n <= bytes.length - pattern.length; n++) {
			for (int k = 0; k < pattern.length; k++) {
				if (bytes[n + k] != pattern[k]) {
					continue outer;
				}
			}
			return n;
		}
		return -1;
	}

	private ReanalyzeResult reanalyze() throws Exception {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("action", "reanalyze");
		FakeResponse response = post("/" + TRIP + "/", "{}", SharingFixture.ALICE, parameters);
		assertEquals(body(response), HttpServletResponse.SC_OK, response.status());
		return ReanalyzeResult.readReanalyzeResult(reader(body(response)));
	}

	private AlbumInfo served() throws Exception {
		return album(get("/" + TRIP + "/", "json", SharingFixture.ALICE));
	}

	/** One sidecar part of a video with the given further fields, as an older build wrote it. */
	private static String video(String name, String kind, int width, int height, String more) {
		return "[\"ImagePart\",{\"name\":\"" + name + "\",\"kind\":\"" + kind + "\",\"width\":" + width
			+ ",\"height\":" + height + (more.isEmpty() ? "" : "," + more) + "}]";
	}

	/** Writes the sidecar of an album with the given parts, as an older build wrote it. */
	private void album(String path, String parts) throws Exception {
		Path folder = _base.resolve(path);
		Files.createDirectories(folder);
		Files.write(folder.resolve("index.json"),
			("[\"AlbumInfo\",{\"title\":\"" + folder.getFileName() + "\",\"parts\":[" + parts + "]}]")
				.getBytes(StandardCharsets.UTF_8));
	}

	private File file(String album, String name) throws Exception {
		Path folder = _base.resolve(album);
		Files.createDirectories(folder);
		return folder.resolve(name).toFile();
	}

	/** The album as its sidecar file says, read without any server. */
	private AlbumInfo sidecarOnDisk(String path) throws Exception {
		return (AlbumInfo) de.haumacher.imageServer.shared.model.Resource.readResource(reader(
			Files.readString(_base.resolve(path).resolve("index.json"), StandardCharsets.UTF_8)));
	}

	private static ImagePart image(AlbumInfo album, String name) {
		for (AlbumPart part : album.getParts()) {
			if (part instanceof ImagePart && ((ImagePart) part).getName().equals(name)) {
				return (ImagePart) part;
			}
			if (part instanceof ImageGroup) {
				for (ImagePart member : ((ImageGroup) part).getImages()) {
					if (member.getName().equals(name)) {
						return member;
					}
				}
			}
		}
		fail("No part '" + name + "' in the album.");
		return null;
	}
}
