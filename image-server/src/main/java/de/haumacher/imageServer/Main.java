/*
 * Copyright (c) 2020 Bernhard Haumacher. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.auth.AuthMode;
import de.haumacher.imageServer.auth.AuthService;
import de.haumacher.imageServer.auth.DeviceCodeStore;
import de.haumacher.imageServer.auth.InvitationStore;
import de.haumacher.imageServer.auth.InviteMode;
import de.haumacher.imageServer.auth.LibraryMigration;
import de.haumacher.imageServer.auth.LibraryMigration.MigrationRefused;
import de.haumacher.imageServer.auth.ShareStore;
import de.haumacher.imageServer.auth.SpaceAlias;
import de.haumacher.imageServer.auth.SpaceMode;
import de.haumacher.imageServer.auth.Spaces;
import de.haumacher.imageServer.auth.SpacesMigration;
import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.imageServer.shared.ui.Settings;
import de.haumacher.util.servlet.ResourceServlet;
import java.io.File;
import java.io.IOException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import net.sourceforge.argparse4j.ArgumentParsers;
import net.sourceforge.argparse4j.helper.HelpScreenException;
import net.sourceforge.argparse4j.impl.type.FileArgumentType;
import net.sourceforge.argparse4j.inf.Argument;
import net.sourceforge.argparse4j.inf.ArgumentParser;
import net.sourceforge.argparse4j.inf.ArgumentParserException;
import net.sourceforge.argparse4j.inf.ArgumentType;
import net.sourceforge.argparse4j.inf.Namespace;
import org.eclipse.jetty.server.ForwardedRequestCustomizer;
import org.eclipse.jetty.server.HttpConfiguration;
import org.eclipse.jetty.server.HttpConnectionFactory;
import org.eclipse.jetty.server.Server;
import org.eclipse.jetty.server.ServerConnector;
import org.eclipse.jetty.server.handler.HandlerCollection;
import org.eclipse.jetty.servlet.ServletHolder;
import org.eclipse.jetty.webapp.WebAppContext;

/**
 * Starts the image server.
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
public class Main {

	/**
	 * Prefix for resources served from <code>META-INF/resources</code>.
	 */
	public static final String STATIC_PREFIX = "";

	/**
	 * Image server main method.
	 */
	public static void main(String[] args) throws Exception {
		ArgumentParser parser = ArgumentParsers.newFor("imageserver").build().description("Start the image server");
		ArgumentType<Integer> type = new ArgumentType<Integer>() {
			@Override
			public Integer convert(ArgumentParser self, Argument arg, String value) throws ArgumentParserException {
				return Integer.parseInt(value);
			}
		};
		parser.addArgument("-p", "--port").type(type).setDefault(8080).help("The port to start the server.");
		parser.addArgument("-b", "--basepath").type(new FileArgumentType()).setDefault(new File(".")).help("The path containing albums to serve");
		parser.addArgument("-c", "--contextpath").setDefault("").help("The context path the albums are available over HTTP");
		parser.addArgument("-w", "--webroot").type(new FileArgumentType()).help(
			"A directory with the web application to serve (e.g. the output of 'flutter build web'), "
				+ "taking precedence over the web application bundled into this JAR");
		parser.addArgument("-a", "--auth").choices("off", "writes", "all").setDefault("writes").help(
			"What requires a device paired with this server: 'off' serves every request, "
				+ "'writes' refuses anonymous changes and uploads, 'all' refuses anonymous reads as well");
		parser.addArgument("--spaces").choices("auto", "single", "multi").setDefault("auto").help(
			"Whether this server hosts one space or several (issue #82): 'auto' decides from the "
				+ "folder tree — multi as soon as one folder directly below the base folder carries "
				+ "'.valbum/space.json', single otherwise — and 'single'/'multi' say so outright");
		parser.addArgument("--preview-threads").type(type).help(
			"How many thumbnails are generated at the same time (issue #69); the default is the "
				+ "number of processors, and the system property 'valbum.previewThreads' does the "
				+ "same. Serving an already cached thumbnail is never throttled");
		parser.addArgument("--sweep-seconds").type(type).help(
			"How often every folder of the library is checked for changes nobody browsed (issue #236): "
				+ "one stat per folder, so that photos copied in by hand are hashed and prepared without a "
				+ "restart; the default is 60");
		parser.addArgument("--pairing-secret").help(
			"Retired by issue #89; the server refuses to start when it is given. Use --admin-code, "
				+ "or let the server print a fresh sign-in code for the administrator at start-up");
		parser.addArgument("--admin-code").help(
			"The sign-in code the server prints for the administrator of a space that has no "
				+ "signed-in device yet, instead of a random one (issue #89): " + DeviceCodeStore.CODE_LENGTH
				+ " characters of '" + DeviceCodeStore.ALPHABET + "', a dash between groups allowed. "
				+ "It is issued anew at every start while the administrator has no device, and never "
				+ "once they have one");
		parser.addArgument("--list-jobs").action(net.sourceforge.argparse4j.impl.Arguments.storeTrue()).help(
			"Print the one-time jobs of this server and their options in a machine-readable form "
				+ "(issue #180, read by valbum-admin) and exit");
		Jobs.addTo(parser);

		Namespace ns;
		try {
			ns = parser.parseArgs(args);
		} catch (HelpScreenException ex) {
			System.exit(-1);
			return;
		} catch (ArgumentParserException ex) {
			parser.handleError(ex);
			System.exit(-1);
			return;
		}

		if (Boolean.TRUE.equals(ns.getBoolean("list_jobs"))) {
			Jobs.list(System.out);
			System.exit(0);
			return;
		}

		String retired = retiredSecret(ns.getString("pairing_secret"));
		if (retired != null) {
			System.err.println(retired);
			System.exit(-1);
			return;
		}

		String codeProblem = adminCodeProblem(ns.getString("admin_code"));
		if (codeProblem != null) {
			System.err.println(codeProblem);
			System.exit(-1);
			return;
		}

		Integer job = Jobs.run(ns);
		if (job != null) {
			System.exit(job.intValue());
			return;
		}

		// The settings that are no business of the command line: the public address and the mail
		// account, read from the environment (/etc/default/valbum, compose.yaml), see #199.
		ServerEnvironment environment;
		try {
			environment = ServerEnvironment.read(System.getenv());
		} catch (ServerEnvironment.Invalid ex) {
			System.err.println("Cannot start: " + ex.getMessage());
			System.exit(-1);
			return;
		}

		new Main(ns, environment).start();
	}

	static Path basePath(Namespace ns) {
		File basePath = ns.get("basepath");
		return basePath.toPath();
	}

	static SpaceMode spaceMode(Namespace ns) {
		return SpaceMode.parse(ns.getString("spaces"));
	}

	/**
	 * Creates a space on disk, see {@link SpaceCreation}.
	 *
	 * @return The process exit code: <code>0</code> if the space was created, <code>1</code> if it
	 *         was refused (nothing was written then).
	 */
	static int createSpace(Path basePath, String folder, String name, String anonymous, String faces,
			String timeZone, SpaceMode spaces) {
		try {
			SpaceCreation.Report report =
				SpaceCreation.create(basePath, folder, name, anonymous, faces, timeZone, spaces);
			System.out.println("Creating the space '" + folder + "' in '" + basePath + "':");
			for (String line : report.getLines()) {
				System.out.println("  " + line);
			}
			return 0;
		} catch (SpaceCreation.Refused | IOException ex) {
			System.err.println("Cannot create the space: " + ex.getMessage());
			return 1;
		}
	}

	/**
	 * Moves a single-space library into a space of its own, see {@link SpaceMove}.
	 *
	 * @return The process exit code: <code>0</code> if the library was moved, <code>1</code> if it
	 *         was refused (nothing was moved then) or failed.
	 */
	static int moveIntoSpace(Path basePath, String folder, String name, AuthMode auth, SpaceMode spaces) {
		try {
			SpaceCreation.Report report = SpaceMove.move(basePath, folder, name, auth, spaces);
			System.out.println("Moving the library in '" + basePath + "' into the space '" + folder + "':");
			for (String line : report.getLines()) {
				System.out.println("  " + line);
			}
			return 0;
		} catch (SpaceCreation.Refused | IOException ex) {
			System.err.println("Cannot move the library into a space: " + ex.getMessage());
			return 1;
		}
	}

	/**
	 * Replaces the redacted copies of the library by their originals, see {@link ReplaceOriginals}.
	 *
	 * @return The process exit code: <code>0</code> if the run went through (a skipped file is
	 *         reported, not a failure), <code>1</code> if it was refused (nothing was touched then).
	 */
	static int replaceOriginals(Path basePath, Path folder, SpaceMode spaces, boolean dryRun) {
		try {
			ReplaceOriginals.Report report = ReplaceOriginals.run(basePath, folder, spaces, dryRun);
			System.out.println((dryRun ? "Dry run: replacing" : "Replacing") + " the redacted copies in '"
				+ basePath + "' by the originals in '" + folder + "':");
			for (String line : report.getLines()) {
				System.out.println("  " + line);
			}
			for (String line : report.getSummary()) {
				System.out.println(line);
			}
			return 0;
		} catch (ReplaceOriginals.Refused ex) {
			System.err.println("Cannot replace the originals: " + ex.getMessage());
			return 1;
		} catch (IOException ex) {
			System.err.println("Cannot replace the originals: " + ex.getMessage());
			return 1;
		}
	}

	/**
	 * Takes over the <code>index.xml</code> files of the first VAlbum, see {@link Valbum1Import}.
	 *
	 * @return The process exit code: <code>0</code> if every folder went through (a folder left
	 *         alone is reported, not a failure), <code>1</code> if the run was refused (nothing was
	 *         touched then) or a folder failed.
	 */
	static int importValbum1(Path basePath, String folder, SpaceMode spaces, boolean dryRun) {
		try {
			Valbum1Import.Report report = Valbum1Import.run(basePath, folder, spaces, dryRun);
			System.out.println((dryRun ? "Dry run: importing" : "Importing") + " the albums of the first VAlbum below '"
				+ folder + "' in '" + basePath + "':");
			for (String line : report.getLines()) {
				System.out.println("  " + line);
			}
			System.out.println(report.getSummary());
			return report.getFailed() == 0 ? 0 : 1;
		} catch (Valbum1Import.Refused | IOException ex) {
			System.err.println("Cannot import the albums of the first VAlbum: " + ex.getMessage());
			return 1;
		}
	}

	/**
	 * What a server started with the retired <code>--pairing-secret</code> is refused with (#89).
	 *
	 * <p>
	 * Refused, never ignored: somebody who wrote a secret into <code>/etc/default/valbum</code>
	 * believes it guards their library, and starting anyway would leave them believing it. The one
	 * line names what does the job now.
	 * </p>
	 *
	 * @return The message to print, <code>null</code> if no secret was given.
	 */
	static String retiredSecret(String secret) {
		if (secret == null || secret.isEmpty()) {
			return null;
		}
		return "--pairing-secret is gone (issue #89). This server prints a single-use sign-in code "
			+ "for the administrator of every space that has no signed-in device yet, valid "
			+ DeviceCodeStore.LIFETIME_MINUTES + " minutes; restart for a new one. Use --admin-code <code> "
			+ "to fix that code instead of taking the printed one.";
	}

	/**
	 * What a server started with an unusable <code>--admin-code</code> is refused with (#89).
	 *
	 * @return The message to print, <code>null</code> if the code is one this server could issue
	 *         itself (or none was given).
	 */
	static String adminCodeProblem(String code) {
		if (code == null || code.isEmpty()) {
			return null;
		}
		try {
			DeviceCodeStore.checkCode(code);
			return null;
		} catch (IllegalArgumentException ex) {
			return "Cannot use --admin-code: " + ex.getMessage();
		}
	}

	/**
	 * Runs the explicit migration to the space model, see {@link SpacesMigration}.
	 *
	 * @return The process exit code: <code>0</code> if the library was migrated (or already is one
	 *         space), non-zero if the migration was refused (nothing was moved then).
	 */
	static int migrateToSpaces(Path basePath) {
		try {
			SpacesMigration.Report report = SpacesMigration.migrate(basePath);
			System.out.println("Migrating '" + basePath + "' to the space model:");
			for (String line : report.getLines()) {
				System.out.println("  " + line);
			}
			if (report.getSpaces().isEmpty()) {
				System.out.println("This server now runs in single-space mode.");
			} else {
				System.out.println("This server now hosts " + report.getSpaces().size() + " space(s): "
					+ String.join(", ", report.getSpaces()));
			}
			return 0;
		} catch (SpacesMigration.MigrationRefused ex) {
			System.err.println("Cannot migrate to spaces: " + ex.getMessage());
			return 1;
		} catch (IOException ex) {
			System.err.println("Cannot migrate to spaces: " + ex.getMessage());
			return 1;
		}
	}

	/**
	 * Runs the explicit library migration, see {@link LibraryMigration}.
	 *
	 * @return The process exit code: <code>0</code> if the library was moved, non-zero if the
	 *         migration was refused (nothing was moved then).
	 */
	static int migrateLibrary(Path basePath, String userName) {
		try {
			List<String> moved = LibraryMigration.migrate(basePath, userName);
			System.out.println("Moved " + moved.size() + " entries of '" + basePath + "' into '"
				+ basePath.resolve(userName) + "':");
			for (String entry : moved) {
				System.out.println("  " + entry);
			}
			System.out.println("The library owner is now '" + userName + "' with the space '" + userName + "'.");
			return 0;
		} catch (MigrationRefused ex) {
			System.err.println("Cannot migrate the library: " + ex.getMessage());
			return 1;
		} catch (IOException ex) {
			System.err.println("Cannot migrate the library: " + ex.getMessage());
			return 1;
		}
	}

	private final int _port;
	private final String _contextPath;
	private final File _basePath;

	private final File _webRoot;

	private final AuthMode _authMode;

	private final InviteMode _inviteMode;

	private final String _adminCode;

	private final SpaceMode _spaceMode;

	private final ServerEnvironment _environment;

	/**
	 * Creates a {@link Main} with nothing configured in the environment.
	 */
	public Main(Namespace ns) {
		this(ns, ServerEnvironment.NONE);
	}

	/**
	 * Creates a {@link Main}.
	 *
	 * @param environment
	 *        What the environment configures, see {@link ServerEnvironment}.
	 */
	public Main(Namespace ns, ServerEnvironment environment) {
		_environment = environment;
		_port = ns.getInt("port");
		_basePath = ns.get("basepath");
		_contextPath = normlizeContextPath(ns.get("contextpath"));
		_webRoot = ns.get("webroot");
		_authMode = AuthMode.parse(ns.getString("auth"));
		// Only an administrator invites into a space since issue #83; the option is gone.
		_inviteMode = InviteMode.MEMBERS;

		Integer previewThreads = ns.get("preview_threads");
		if (previewThreads != null) {
			PreviewCache.setPermitCount(previewThreads.intValue());
		}

		Integer sweepSeconds = ns.get("sweep_seconds");
		if (sweepSeconds != null) {
			de.haumacher.imageServer.pipeline.FolderPipeline.setDefaultSweepMillis(sweepSeconds.longValue() * 1000);
		}

		String adminCode = ns.getString("admin_code");
		_adminCode = adminCode == null || adminCode.isEmpty() ? null : DeviceCodeStore.checkCode(adminCode);
		_spaceMode = SpaceMode.parse(ns.getString("spaces"));
	}

	private void start() throws Exception {
		Spaces spaces = Spaces.detect(_basePath.toPath(), _spaceMode, _authMode, _inviteMode);
		// One inbox per space, settled once and written into its space.json, see issue #226 --
		// before the servlets are built, which ask the configuration where it is.
		List<String> inboxes = InboxMigration.settleAll(spaces);
		final Server server = createServer(_port, _contextPath, _basePath, _webRoot, spaces, _environment);
		server.start();

		System.out.println("Image server started: http://localhost:" + _port + _contextPath + "/ serving folder: " + _basePath);
		if (_webRoot != null) {
			System.out.println("Serving the web application from: " + _webRoot);
		}
		System.out.println("Preview generation: " + PreviewCache.permitCount() + " at a time");
		String renditions = VideoRenditions.unavailability();
		System.out.println(renditions == null
			? "Video renditions: available, transcoding with '" + VideoRenditions.encoderName() + "'"
			: "Video renditions: NOT available - " + renditions);
		System.out.println("Authentication: " + _authMode.protocolName());
		for (String line : environmentReport(_environment)) {
			System.out.println(line);
		}
		System.out.println(placesReport(_environment, _basePath.toPath()));
		System.out.println(cacheReport(_environment));
		System.out.println(indexReport(_environment));
		System.out.println(_environment.getEmbedder().report(_basePath.toPath()));
		System.out.println("Spaces: " + spaces.getMode().protocolName());
		if (spaces.getMode() == SpaceMode.MULTI && spaces.getSpaces().isEmpty()) {
			System.out.println("  (no folder below the base folder carries .valbum/space.json; "
				+ "every address is answered with 'no such space')");
		}
		if (spaces.alias() != null) {
			System.out.println("  The old addresses " + _contextPath + "/, " + _contextPath + "/data/, "
				+ _contextPath + "/s/... and " + _contextPath + "/i/... answer as the space '"
				+ spaces.alias().getSegment() + "' (" + UserStore.DIRECTORY_NAME + "/" + SpaceAlias.FILE_NAME
				+ "; delete it to end that).");
		} else if (spaces.aliasProblem() != null) {
			System.out.println("  " + spaces.aliasProblem());
		}
		for (String line : inboxes) {
			System.out.println("  " + line);
		}
		// A duplicates folder of an older version, which nothing writes to any more: named once,
		// never moved and never deleted, see issue #109.
		String legacy = spaces.getMode() == SpaceMode.MULTI
			? DeleteService.legacyDuplicates(_basePath.toPath())
			: null;
		if (legacy != null) {
			System.out.println(legacy);
		}
		if (_authMode != AuthMode.OFF) {
			for (Spaces.Space space : spaces.getSpaces()) {
				for (String line : reportSpace(spaces, space, _adminCode)) {
					System.out.println(line);
				}
			}
		}
		server.join();
	}

	/** What a start-up says about the gazetteer of issue #234. */
	static String placesReport(ServerEnvironment environment, Path basePath) {
		Path dir = environment.geonamesDirectory(basePath);
		if (dir == null) {
			return "Place names: off";
		}
		long budget = environment.getGeonamesMemory() > 0 ? environment.getGeonamesMemory()
			: de.haumacher.imageServer.places.Places.defaultBudget();
		return "Place names: GeoNames (CC BY 4.0) in " + dir.toAbsolutePath() + " ("
			+ ServerEnvironment.GEONAMES_DIR + "), countries downloaded on demand from "
			+ de.haumacher.imageServer.places.GeoNamesStore.GEONAMES + ", at most " + budget / (1024 * 1024)
			+ " MB of them in memory (" + ServerEnvironment.GEONAMES_MEMORY + ")";
	}

	/** What a start-up says about the memory of the album cache, see issue #245. */
	static String cacheReport(ServerEnvironment environment) {
		long budget = environment.cacheBudget();
		long photos = budget / de.haumacher.imageServer.cache.ResourceCache.BYTES_PER_PART;
		return "Album cache: at most " + budget / (1024 * 1024) + " MB in memory (" + ServerEnvironment.CACHE_MEMORY
			+ "), about " + photos + " photos at " + de.haumacher.imageServer.cache.ResourceCache.BYTES_PER_PART
			+ " bytes each, some " + photos / 100 + " albums of 100";
	}

	/** What a start-up says about the memory of the spaces' indexes, see issue #264. */
	static String indexReport(ServerEnvironment environment) {
		return "Index: H2 and Lucene in <space>/" + UserStore.DIRECTORY_NAME + "/"
			+ de.haumacher.imageServer.index.SpaceIndex.DIRECTORY_NAME + ", rebuilt from the albums when missing or "
			+ "unreadable, at most " + environment.indexBudget() / (1024 * 1024) + " MB of it in memory ("
			+ ServerEnvironment.INDEX_MEMORY + ")";
	}

	/**
	 * Says who administers the given space, and prints its seat code while nobody signed in (#89).
	 *
	 * <p>
	 * The lines are answered rather than printed, so that a test can read what a start-up says
	 * without reading the console. The seat code is issued here and nowhere else: a space whose
	 * administrator already has a device gets none, which is what keeps the printed code from
	 * being the standing master key the pairing secret was.
	 * </p>
	 *
	 * @param fixedCode
	 *        What <code>--admin-code</code> fixed the seat code to, <code>null</code> for a random
	 *        one.
	 */
	static List<String> reportSpace(Spaces spaces, Spaces.Space space, String fixedCode) {
		List<String> lines = new ArrayList<>();
		String named;
		try {
			// A library written before Phase 6 could have a nameless owner *with* devices; in a
			// space the administrator is one user among several and needs a name, see issue #86.
			// A nameless administrator without devices is the fresh seat of issue #89 and is named
			// by whoever redeems the code below.
			named = space.getAuth().nameNamelessOwner(space.getSegment());
		} catch (IOException ex) {
			named = null;
			lines.add("Cannot name the administrator of '" + space.getRoot() + "': " + ex.getMessage());
		}
		if (named != null) {
			lines.add("Named the administrator of "
				+ (space.getSegment().isEmpty() ? "this library" : "space '" + space.getSegment() + "'")
				+ " '" + named + "' (it had no name); every device keeps working.");
		}
		String where = spaces.getMode() == SpaceMode.SINGLE
			? "Library owner: "
			: "Space '" + space.getSegment() + "' (" + space.getConfig().getName() + ", anonymous: "
				+ space.getConfig().getAnonymous() + "), admin: ";
		UserStore.User owner = space.getAuth().getUsers() == null ? null : space.getAuth().getUsers().getOwner();
		if (owner == null) {
			lines.add(where + "not signed in yet");
		} else {
			lines.add(where + "'" + (owner.getName().isEmpty() ? "<unnamed>" : owner.getName())
				+ "'" + (spaces.getMode() == SpaceMode.SINGLE
					? ", space: " + (owner.getSpace().isEmpty() ? "<the base folder>" : owner.getSpace())
					: ""));
		}
		try {
			DeviceCodeStore.Issued seat = space.getAuth().issueSeatCode(fixedCode);
			if (seat != null) {
				lines.add(seatCodeLine(space, seat.getCode()));
			}
		} catch (IOException ex) {
			lines.add("Cannot issue a sign-in code for the administrator of '" + space.getRoot() + "': "
				+ ex.getMessage());
		}
		return lines;
	}

	/** The one line that says how to sign the administrator of a space in, see issue #89. */
	static String seatCodeLine(Spaces.Space space, String code) {
		return (space.getSegment().isEmpty() ? "This library" : "Space '" + space.getSegment() + "'")
			+ ": sign the administrator in with the code " + DeviceCodeStore.format(code) + " (valid "
			+ DeviceCodeStore.LIFETIME_MINUTES + " minutes, once; restart the server for a new one).";
	}

	/**
	 * Builds the server, not yet started.
	 *
	 * <p>
	 * The server has no way of knowing its public surface: behind a reverse proxy it is reached as
	 * <code>https://home.example.org/valbum/</code> and sees <code>http://localhost:8082/</code>.
	 * So it never spells an absolute URL to itself (issue #62): a redirect is sent with the path it
	 * was given (<code>Location: /valbum/data/.../?type=json</code>), which the client resolves
	 * against the URL it actually used, and when a proxy does say where the request came from
	 * (<code>X-Forwarded-Proto</code>, <code>X-Forwarded-Host</code>, <code>Forwarded</code>), the
	 * request reports that surface as its scheme, host and port.
	 * </p>
	 *
	 * @param port
	 *        The port to listen on, <code>0</code> for any free one (a test).
	 */
	static Server createServer(int port, String contextPath, File basePath, File webRoot, AuthService auth)
			throws IOException {
		return createServer(port, contextPath, basePath, webRoot, Spaces.singleSpace(basePath.toPath(), auth));
	}

	/**
	 * Builds the server for the given spaces, see {@link #createServer(int, String, File, File, AuthService)}.
	 */
	static Server createServer(int port, String contextPath, File basePath, File webRoot, Spaces spaces)
			throws IOException {
		return createServer(port, contextPath, basePath, webRoot, spaces, ServerEnvironment.NONE);
	}

	/**
	 * What a start-up says about the settings of the environment, see issue #199; never the
	 * password.
	 */
	static List<String> environmentReport(ServerEnvironment environment) {
		List<String> lines = new ArrayList<>();
		lines.add("Public address: " + (environment.getPublicUrl() == null
			? "not configured (" + ServerEnvironment.PUBLIC_URL + "), taken from each request"
			: environment.getPublicUrl()));
		lines.add("E-mail codes: " + (environment.getMail() == null
			? "not configured (" + ServerEnvironment.SMTP_HOST + "), no address can be proven by mail"
			: "sent through " + environment.getMail()));
		lines.add(oidcReport(environment));
		lines.add(passkeyReport(environment));
		return lines;
	}

	/**
	 * The line that says whether passkeys are offered, see issue #204: only with a public address,
	 * whose host is the relying party.
	 */
	static String passkeyReport(ServerEnvironment environment) {
		de.haumacher.imageServer.passkeys.Passkeys passkeys = environment.passkeys();
		if (!passkeys.isAvailable()) {
			return "Passkeys: not offered (" + ServerEnvironment.PUBLIC_URL + " is not set)";
		}
		return "Passkeys: offered for " + passkeys.getRpId() + " (origin " + passkeys.getOrigin() + ")";
	}

	/**
	 * The line that says which providers of OpenID Connect are offered, see issue #200: their names
	 * and the redirect address to register with them, never a client id or secret.
	 */
	static String oidcReport(ServerEnvironment environment) {
		java.util.List<de.haumacher.imageServer.oidc.OidcProvider> providers = environment.getOidcProviders();
		if (providers.isEmpty()) {
			return "Sign-in with Google or another OpenID Connect provider: not configured ("
				+ ServerEnvironment.OIDC_PREFIX + "GOOGLE" + ServerEnvironment.OIDC_CLIENT_ID + ")";
		}
		String names = providers.stream().map(Object::toString).collect(java.util.stream.Collectors.joining(", "));
		if (environment.getPublicUrl() == null) {
			return "Sign-in with " + names + ": configured, but not offered - " + ServerEnvironment.PUBLIC_URL
				+ " is not set, and the provider needs the public address to send the browser back to";
		}
		return "Sign-in with " + names + ": offered; the redirect address to register with the provider is "
			+ de.haumacher.imageServer.oidc.OidcLogins.redirectUri(environment.getPublicUrl());
	}

	/**
	 * Builds the server for the given spaces and the settings of the environment, see
	 * {@link #createServer(int, String, File, File, AuthService)} and issue #199.
	 */
	static Server createServer(int port, String contextPath, File basePath, File webRoot, Spaces spaces,
			ServerEnvironment environment) throws IOException {
		// One proof by mailed code for the whole server, so that its rate limits count across
		// every space, see issue #199.
		de.haumacher.imageServer.mail.EmailProofs proofs = environment.emailProofs();
		// One sign-in through OpenID Connect for the whole server: one callback serves every space,
		// see issue #200.
		de.haumacher.imageServer.oidc.OidcLogins oidc = environment.oidcLogins();
		// One relying party for the whole server: the host of the public address, see issue #204.
		de.haumacher.imageServer.passkeys.Passkeys passkeys = environment.passkeys();
		// One gazetteer for the whole server: a country is downloaded and held once, whichever
		// space's photos lie in it, see issue #234.
		de.haumacher.imageServer.places.Places places = environment.places(basePath.toPath());
		// One embedder of the content search for the whole server, see issue #257: nothing is
		// started or downloaded before a space that has it on asks for a vector.
		de.haumacher.imageServer.content.Embedder embedder = environment.getEmbedder().create(basePath.toPath());
		final Server server = new Server();
		if (embedder != null) {
			server.addEventListener(new org.eclipse.jetty.util.component.LifeCycle.Listener() {
				@Override
				public void lifeCycleStopped(org.eclipse.jetty.util.component.LifeCycle event) {
					// The service this server started ends with it.
					embedder.close();
				}
			});
		}

		HttpConfiguration config = new HttpConfiguration();
		config.setRelativeRedirectAllowed(true);
		config.addCustomizer(new ForwardedRequestCustomizer());
		ServerConnector connector = new ServerConnector(server, new HttpConnectionFactory(config));
		connector.setPort(port);
		server.addConnector(connector);

		HandlerCollection handlers = new HandlerCollection();

		WebAppContext webapp = new WebAppContext();
		webapp.setContextPath(contextPath);
		webapp.setResourceBase(basePath.toString());
		Path webRootPath = webRoot == null ? null : webRoot.toPath();
		// The same application is served below "/s/<token>/" (a share link, issue #51) and
		// "/i/<token>/" (an invitation, issue #52), so that either opens it with its own base href;
		// the static handler never looks at the token.
		ResourceServlet app = application(webRootPath);
		// A page load of a dead invitation address is the start page of its space, see issue #88.
		app.setSessionGuard(new InvitationRedirect(spaces));
		if (spaces.getMode() == SpaceMode.SINGLE) {
			ImageServlet data = new ImageServlet(basePath, spaces.single().getAuth(), "",
				spaces.single().getConfig());
			// What the administrator saves in the app is what the space says from then on (#297).
			data.onReconfigured(spaces.single()::reconfigure);
			// Before anything is read, see issue #245.
			data.setCacheMemory(environment.cacheBudget());
			data.setIndexMemory(environment.indexBudget());
			data.setEmailProofs(proofs);
			data.setOidcLogins(oidc);
			data.setPasskeys(passkeys);
			data.setPlaces(places);
			data.setEmbedder(embedder);
			// Every photo of the space knows its hash from here on, see issue #118: one low
			// priority thread that reads the library once and then keeps out of the way.
			data.startIndexing();
			// What a messenger reads when a share link is posted, see issue #104.
			sharePreview(app, spaces, segment -> data, environment);
			webapp.addServlet(new ServletHolder(data), Settings.DATA_PREFIX + "/*");
			webapp.addServlet(new ServletHolder(app), STATIC_PREFIX + "/*");
		} else {
			// The space is the first path segment: one door decides which space a request reaches,
			// and the application is rebased onto "/<space>/" like a share session, see SpaceServlet.
			app.setBaseSegments(spaces.segments());
			SpaceServlet front = new SpaceServlet(spaces, app);
			// One budget for all spaces together, before anything is read, see issue #245.
			front.setCacheMemory(environment.cacheBudget());
			front.setIndexMemory(environment.indexBudget());
			front.setPlaces(places);
			front.setEmbedder(embedder);
			// Each space indexes its own photos, and nobody else's, see issue #118.
			front.startIndexing();
			front.setEmailProofs(proofs);
			front.setOidcLogins(oidc);
			front.setPasskeys(passkeys);
			sharePreview(app, spaces, front::dataOf, environment);
			webapp.addServlet(new ServletHolder(front), STATIC_PREFIX + "/*");
		}
		// The one address a provider sends the browser back to, for every space (issue #200); a
		// longer prefix than the application's, so it is answered here in either mode.
		webapp.addServlet(new ServletHolder(new OidcCallbackServlet(oidc)),
			"/" + de.haumacher.imageServer.oidc.OidcLogins.URL_SEGMENT + "/*");
		webapp.setClassLoader(Main.class.getClassLoader());

		handlers.addHandler(webapp);

		if (!contextPath.equals("")) {
			WebAppContext redirect = new WebAppContext();
			redirect.setContextPath("");
			redirect.setResourceBase(basePath.toString());
			redirect.addServlet(new ServletHolder(new RedirectServlet(contextPath + "/")), "/");
			handlers.addHandler(redirect);
		}

		server.setHandler(handlers);
		return server;
	}

	/**
	 * The static handler of the application, with every base it is served under besides the context
	 * root: a share link <code>/s/&lt;token&gt;/</code> (issue #51), an invitation
	 * <code>/i/&lt;token&gt;/</code> (issue #52), and the overview of what is shared with a contact,
	 * <code>/shared/</code>, a base of its own whose albums are <code>/shared/&lt;link id&gt;/</code>
	 * (issue #267).
	 */
	static ResourceServlet application(Path webRoot) {
		ResourceServlet app = new ResourceServlet(webRoot, Settings.DATA_PREFIX, ShareStore.URL_SEGMENT,
			InvitationStore.URL_SEGMENT, AuthService.SHARED_SEGMENT);
		app.setBarePrefixes(AuthService.SHARED_SEGMENT);
		return app;
	}

	/**
	 * Teaches the static handler what a share link is worth showing, see issue #104.
	 *
	 * <p>
	 * Two questions, one answer: the page of a share base carries the Open Graph tags of the
	 * shared album, and the one picture those tags name is answered below the link itself.
	 * </p>
	 */
	private static void sharePreview(ResourceServlet app, Spaces spaces,
			java.util.function.Function<String, ImageServlet> data, ServerEnvironment environment) {
		SharePreview preview = new SharePreview(spaces, data);
		// The card is read by a messenger, an outside party: the configured public address where
		// there is one, see issue #199.
		preview.setPublicUrl(environment.getPublicUrl());
		app.setPageDecorator(preview);
		app.setSessionResource(preview);
	}

	private String normlizeContextPath(String contextPath) {
		if (!contextPath.isEmpty()) {
			if (!contextPath.startsWith("/")) {
				contextPath = "/" + contextPath;
			}
			while (contextPath.endsWith("/")) {
				contextPath = contextPath.substring(0, contextPath.length() - 1);
			}
		}
		return contextPath;
	}

}
