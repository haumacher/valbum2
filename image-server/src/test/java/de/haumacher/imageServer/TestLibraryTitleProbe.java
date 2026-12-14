/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.SpaceStore;
import de.haumacher.imageServer.cache.ResourceCache;
import de.haumacher.imageServer.mail.EmailProofs;
import de.haumacher.imageServer.mail.TestEmailProofs.CapturingMailer;
import de.haumacher.imageServer.mail.TestEmailProofs.TestClock;
import de.haumacher.imageServer.shared.model.ListingInfo;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.model.TotpSetup;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Collections;
import java.util.List;

/**
 * Probe of issue #345: through settings saves of this app (which carries no name), a title given to
 * the start page and a restart, the mail, the authenticator and the start page itself say one and
 * the same title.
 */
@SuppressWarnings("javadoc")
public class TestLibraryTitleProbe extends PersonalLinkTestCase {

	private static final String ALICES = "alice@web.de";

	private TestClock _clock;

	private CapturingMailer _mailer;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_clock = new TestClock();
		_mailer = new CapturingMailer();
	}

	@Override
	protected ImageServlet servlet() throws Exception {
		ImageServlet result = super.servlet();
		result.setEmailProofs(new EmailProofs(_mailer, _clock, Runnable::run));
		return result;
	}

	public void testTheStartPageTheMailAndTheAuthenticatorSayOneTitle() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");

		// This app saves the library settings: it carries no name.
		saveSettingsWithoutAName();
		assertEquals("The Family", storedName());
		assertSaid("The Family");

		saveTitle("/", "Familie");
		assertOneTitle("Familie");

		// The settings saved again, still without a name.
		saveSettingsWithoutAName();
		assertOneTitle("Familie");

		// A new servlet over the same library.
		restartServer();
		assertOneTitle("Familie");
	}

	private void assertOneTitle(String title) throws Exception {
		assertSaid(title);
		assertEquals(title, storedName());
		FakeResponse listing = getAs("/", "json", SharingFixture.ALICE, null);
		assertEquals(listing.body(), 200, listing.status());
		assertEquals(title, ((ListingInfo) Resource.readResource(reader(body(listing)))).getTitle());
	}

	private void saveSettingsWithoutAName() throws Exception {
		String settings = settings();
		String unnamed = settings.replaceFirst("\"name\":\"[^\"]*\"", "\"name\":\"\"");
		FakeResponse saved = postAs("/", "space-settings", unnamed, SharingFixture.ALICE, null);
		assertEquals(saved.body(), 200, saved.status());
	}

	private void assertSaid(String title) throws Exception {
		assertEquals(title, mailedSpace());
		assertEquals(title, issuer());
	}

	/** The name of the space the mail confirming alice's sign-in address says. */
	private String mailedSpace() throws Exception {
		int before = _mailer.sent().size();
		FakeResponse proved = postAs("/", "prove-email", "{\"address\":\"" + ALICES + "\"}", SharingFixture.ALICE,
			null);
		assertEquals(proved.body(), 200, proved.status());
		List<String[]> sent = _mailer.sent();
		assertEquals(before + 1, sent.size());
		String text = sent.get(sent.size() - 1)[2];
		String intro = "for signing in to ";
		int start = text.indexOf(intro);
		assertTrue(text, start >= 0);
		String said = text.substring(start + intro.length(), text.indexOf(":\n", start));
		assertTrue("The signature says it too: " + text, text.endsWith("\n–\n" + said + "\n"));
		return said;
	}

	/** What an authenticator app set up by alice files its entry under. */
	private String issuer() throws Exception {
		FakeResponse response = postAs("/", "totp-setup", "{}", SharingFixture.ALICE, null);
		assertEquals(response.body(), 200, response.status());
		return TotpSetup.readTotpSetup(reader(body(response))).getIssuer();
	}

	/** Saves the folder properties of the given folder with the given title, as alice. */
	private void saveTitle(String pathInfo, String title) throws Exception {
		FakeResponse edited = new FakeResponse();
		servlet().doPut(TestImageServletPut.request(pathInfo, "application/json",
			("[\"ListingInfo\",{\"title\":\"" + title + "\"}]").getBytes(StandardCharsets.UTF_8),
			headers(SharingFixture.ALICE, null), Collections.emptyMap()), edited.response());
		assertEquals(edited.body(), 200, edited.status());
	}

	/** Saves the library settings as an app before issue #345 does: with the name it shows. */
	private void saveName(String name) throws Exception {
		String settings = settings();
		String renamed = settings.replaceFirst("\"name\":\"[^\"]*\"", "\"name\":\"" + name + "\"");
		assertFalse(settings, settings.equals(renamed));
		FakeResponse saved = postAs("/", "space-settings", renamed, SharingFixture.ALICE, null);
		assertEquals(saved.body(), 200, saved.status());
	}

	/** The library settings as the app reads them. */
	private String settings() throws Exception {
		FakeResponse response = getAs("/", "space-settings", SharingFixture.ALICE, null);
		assertEquals(response.body(), 200, response.status());
		return body(response);
	}

	private String storedName() throws Exception {
		return SpaceStore.load(_base, "").getName();
	}

	/** The title the start page is shown with where nobody titled it. */
	private String madeUpTitle() {
		return ResourceCache.genericAlbum(new PathInfo(_base)).getTitle();
	}

	private void spaceJson(String json) throws Exception {
		Files.createDirectories(SpaceStore.file(_base).getParent());
		Files.write(SpaceStore.file(_base), json.getBytes(StandardCharsets.UTF_8));
	}

	private void rootTitle(String title) throws Exception {
		Files.write(_base.resolve("index.json"),
			("[\"ListingInfo\",{\"title\":\"" + title + "\"}]").getBytes(StandardCharsets.UTF_8));
	}

}
