/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.SpaceStore;
import de.haumacher.imageServer.cache.ResourceCache;
import de.haumacher.imageServer.mail.CodeMail;
import de.haumacher.imageServer.mail.EmailProofs;
import de.haumacher.imageServer.mail.TestEmailProofs.CapturingMailer;
import de.haumacher.imageServer.mail.TestEmailProofs.TestClock;
import de.haumacher.imageServer.shared.model.TotpSetup;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Collections;
import java.util.List;

/**
 * Test case for the one title of a library, see issue #345: the sign-in mails and the authenticator
 * apps say the title somebody gave the top-level folder, else the name <code>space.json</code>
 * stores, else the defaults; a title edited is said by the next mail, and a title saved for the
 * top-level folder is the stored name from then on.
 */
@SuppressWarnings("javadoc")
public class TestLibraryTitle extends PersonalLinkTestCase {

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

	public void testTheStartPagesTitleIsSaidInTheMailAndByTheAuthenticator() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		rootTitle("Our Photos");

		assertSaid("Our Photos");
	}

	public void testWithoutATitleTheStoredNameIsSaid() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");

		assertSaid("The Family");
	}

	public void testWithoutATitleAndANameTheDefaultsAreSaid() throws Exception {
		assertEquals(CodeMail.DEFAULT_SPACE_NAME, mailedSpace());
		assertEquals("VAlbum", issuer());
	}

	public void testATitleThatSaysNoMoreThanTheFolderNameIsNoTitle() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		// What the server writes itself into a sidecar it creates: the title made up from the name.
		rootTitle(madeUpTitle());

		assertSaid("The Family");
	}

	public void testAnEditedTitleIsSaidByTheNextMail() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		assertSaid("The Family");

		saveTitle("/", "Holidays");

		assertSaid("Holidays");
	}

	/** The name that can no longer be edited in the app never hides the title the start page shows. */
	public void testTheMadeUpTitleSavedForTheStartPageIsSaid() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		String madeUp = madeUpTitle();

		saveTitle("/", madeUp);

		assertSaid(madeUp);
		assertEquals(madeUp, storedName());
	}

	public void testATitledStartPageIsTheStoredName() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");

		saveTitle("/", "Familie");

		assertEquals("Familie", storedName());
		assertSaid("Familie");
		String first = settings();
		FakeResponse saved = postAs("/", "space-settings", first, SharingFixture.ALICE, null);
		assertEquals(saved.body(), 200, saved.status());
		assertEquals(first, body(saved));
		assertEquals(first, settings());
		assertEquals("Familie", storedName());
	}

	public void testAClearedTitleKeepsTheStoredName() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		saveTitle("/", "Familie");

		saveTitle("/", "");

		assertEquals("Familie", storedName());
		assertSaid("Familie");
	}

	public void testASubFoldersTitleChangesNoName() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		byte[] before = Files.readAllBytes(SpaceStore.file(_base));

		saveTitle("/bob/", "Bob's");

		assertEquals(new String(before, StandardCharsets.UTF_8),
			new String(Files.readAllBytes(SpaceStore.file(_base)), StandardCharsets.UTF_8));
		assertSaid("The Family");
	}

	/** An app before issue #345 still stores its name; the start page's own title wins over it. */
	public void testAnOlderAppsNameIsStoredAndTheOwnTitleWins() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		saveTitle("/", "Familie");

		saveName("Haumachers");

		assertEquals("Haumachers", storedName());
		assertSaid("Familie");

		// A title that is the made-up one is no title of its own: the name answers.
		saveTitle("/", madeUpTitle());
		saveName("Haumachers");
		assertSaid("Haumachers");
	}

	/** A settings file that cannot be read is not written over, and the title stays saved. */
	public void testANameThatCannotBeStoredLosesNoTitle() throws Exception {
		spaceJson("{\"version\":1,\"name\":\"The Family\"}");
		servlet();
		// Broken behind the running server's back: it read the file at its start.
		spaceJson("{\"version\":1,\"name\":");
		byte[] before = Files.readAllBytes(SpaceStore.file(_base));

		saveTitle("/", "Familie");

		assertTrue(new String(Files.readAllBytes(_base.resolve("index.json")), StandardCharsets.UTF_8)
			.contains("Familie"));
		assertEquals(new String(before, StandardCharsets.UTF_8),
			new String(Files.readAllBytes(SpaceStore.file(_base)), StandardCharsets.UTF_8));
		assertEquals("The title is said.", "Familie", issuer());
	}

	/** A library that never stored a settings file gets one, as a save of its settings writes one. */
	public void testWithoutASpaceFileTheTitleIsStoredInANewOne() throws Exception {
		assertFalse(Files.exists(SpaceStore.file(_base)));
		String madeUp = madeUpTitle();

		saveTitle("/", madeUp);

		assertEquals(madeUp, storedName());
		assertSaid(madeUp);
	}

	// --- Helpers. ---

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
