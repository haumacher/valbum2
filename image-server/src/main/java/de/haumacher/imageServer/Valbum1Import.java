/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import com.drew.metadata.Metadata;
import com.drew.metadata.gif.GifHeaderDirectory;
import com.drew.metadata.png.PngDirectory;
import de.haumacher.imageServer.auth.SpaceMode;
import de.haumacher.imageServer.auth.SpaceStore;
import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.imageServer.cache.ImageData;
import de.haumacher.imageServer.cache.ResourceCache;
import de.haumacher.imageServer.coded.CodedPictures;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.Crop;
import de.haumacher.imageServer.shared.model.ImageKind;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Orientation;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.util.Orientations;
import de.haumacher.imageServer.shared.util.UpdateTransient;
import de.haumacher.imageServer.upload.HashCache;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.attribute.BasicFileAttributes;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import org.w3c.dom.Attr;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.NamedNodeMap;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;
import org.xml.sax.InputSource;
import org.xml.sax.SAXException;

/**
 * Taking over the <code>index.xml</code> of the first VAlbum (2001&ndash;2012, a desktop program)
 * into today's <code>index.json</code>, once, see issue #339.
 *
 * <p>
 * Every folder at and below the given one that holds an <code>index.xml</code> in the namespace
 * {@value #NAMESPACE} and at least one photograph gets an <code>index.json</code>:
 * </p>
 *
 * <ol>
 * <li>The album is built exactly as the server builds a new album from its files, by the loader's
 * own path for a folder without a sidecar ({@link ResourceCache#lookup(PathInfo)} without a
 * background): analysis, kinds, raw pairs and broken files as everywhere. Because the loader reads
 * the folder's present <code>index.json</code> and records what it finds beside the photographs,
 * it is run on a scratch folder outside the library that holds a symbolic link to each media file
 * of the album (and to its hash sidecar) and nothing else: nothing in the library is written for
 * it, and the <code>index.json</code> that is to be replaced plays no part.</li>
 * <li>The values of the <code>index.xml</code> are put onto the parts by file name (case-sensitive
 * first, ignoring case where that finds exactly one): title, subtitle, the order of the pictures,
 * description, quality (rating), privacy, rotation, region (crop) and clock adjustment. Pictures
 * the XML does not list follow the listed ones in the loader's order; a picture whose file is gone
 * is left out and reported. Views, the album's settings and the cached <code>info</code> and
 * <code>exif</code> are dropped.</li>
 * <li>The album is written by the one writer of a sidecar,
 * {@link ImageServlet#storeSidecar(File, byte[])}, with the derived fields cleared
 * ({@link ImageServlet#sidecarOf(de.haumacher.imageServer.shared.model.FolderResource)}). A present
 * <code>index.json</code> is renamed to <code>index.json.before-import</code> first (a numbered name
 * where that is taken), so the writer finds none and keeps no backup of its own. Then
 * <code>index.xml</code> is renamed to <code>index.xml.imported</code>, its content untouched, so
 * a second run finds nothing to do there.</li>
 * </ol>
 *
 * <p>
 * No original is opened for writing, renamed or touched: the only file operations in the library
 * are the three above, and the writer's update of the folder's analysis record where the server
 * has recorded the folder before (as on every sidecar write). <code>index.xml~</code> and the
 * <code>web/</code> folder the old program generated are left alone. A dry run builds the albums
 * in the scratch folder as well and prints the same lines, changing nothing.
 * </p>
 *
 * <h2>The rotation</h2>
 *
 * <p>
 * The old <code>rotate</code> is the whole clockwise rotation of the stored pixels: the old program
 * set it from the EXIF orientation and added the user's quarter turns, and never turned by EXIF
 * itself. Today's analysis already shows a photograph upright by its EXIF orientation, so what is
 * stored is the old rotation <em>minus</em> the rotation the EXIF orientation stands for, see
 * {@link #storedOrientation(int, int)}.
 * </p>
 *
 * <h2>The encoding</h2>
 *
 * <p>
 * The declared one; without a declaration UTF-8, and where the bytes are no valid UTF-8,
 * ISO-8859-1, see {@link #source(byte[])}. The JDK's parser reads the file with DTDs and external
 * entities switched off: a file with a <code>DOCTYPE</code> is reported as unreadable, and nothing
 * outside the file is ever read.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
public final class Valbum1Import {

	/** The namespace of the first VAlbum's <code>index.xml</code>. */
	public static final String NAMESPACE = "http://www.haumacher.de/valbum";

	/** The name of the old album file. */
	public static final String XML_NAME = "index.xml";

	/** What an imported <code>index.xml</code> is renamed to. */
	public static final String IMPORTED_NAME = XML_NAME + ".imported";

	/** What a replaced <code>index.json</code> is renamed to. */
	public static final String BEFORE_IMPORT_NAME = "index.json.before-import";

	private static final String INDEX_JSON = "index.json";

	private static final String XSI = XMLConstants.W3C_XML_SCHEMA_INSTANCE_NS_URI;

	private static final Pattern DECLARED_ENCODING =
		Pattern.compile("^<\\?xml[^>]*?\\sencoding\\s*=\\s*[\"']([^\"']+)[\"']");

	private static final Pattern BLANKS = Pattern.compile("[ \\t\\r\\n]+");

	private Valbum1Import() {
		// Static utility.
	}

	/** A run that cannot start; nothing was touched. */
	public static final class Refused extends Exception {
		private static final long serialVersionUID = 1L;

		Refused(String message) {
			super(message);
		}
	}

	/** What a run did, or would do. */
	public static final class Report {
		private final List<String> _lines = new ArrayList<>();

		private String _summary = "";

		private int _imported;

		private int _skipped;

		private int _failed;

		/** One line per folder holding an <code>index.xml</code>, in the order of their paths. */
		public List<String> getLines() {
			return Collections.unmodifiableList(_lines);
		}

		/** The totals. */
		public String getSummary() {
			return _summary;
		}

		/** How many albums were (or would be) written. */
		public int getImported() {
			return _imported;
		}

		/** How many folders with an <code>index.xml</code> were left alone: no photo, another kind. */
		public int getSkipped() {
			return _skipped;
		}

		/** How many folders could not be imported. */
		public int getFailed() {
			return _failed;
		}
	}

	/** A folder that could not be imported, with the reason for the report. */
	private static final class Failed extends Exception {
		private static final long serialVersionUID = 1L;

		Failed(String message) {
			super(message);
		}
	}

	/**
	 * Imports every album of the first VAlbum at and below the given folder.
	 *
	 * @param basePath
	 *        The base folder the server serves.
	 * @param folder
	 *        The folder to start at: absolute, or relative to the base folder; it must lie below
	 *        the base folder (or be it).
	 * @param forced
	 *        The space mode of <code>--spaces</code>, <code>null</code> to decide as the server
	 *        does: the zone of the space a photograph lies in dates it.
	 * @param dryRun
	 *        Whether to report and touch nothing.
	 */
	public static Report run(Path basePath, String folder, SpaceMode forced, boolean dryRun)
			throws Refused, IOException {
		Path base = basePath.toAbsolutePath().normalize();
		if (!Files.isDirectory(base)) {
			throw new Refused("The base folder '" + base + "' is not a folder.");
		}
		if (folder == null || folder.isEmpty()) {
			throw new Refused("No folder given.");
		}
		Path start = base.resolve(folder).normalize();
		if (!Files.isDirectory(start)) {
			throw new Refused("'" + start + "' is not a folder.");
		}
		Path realBase = base.toRealPath();
		Path realStart = start.toRealPath();
		if (!realStart.startsWith(realBase)) {
			throw new Refused("'" + start + "' does not lie below the base folder '" + base + "'.");
		}

		List<Path> folders = folders(start);
		List<Path> spaces = spaces(base, forced);

		Report report = new Report();
		for (Path dir : folders) {
			String path = spell(base, dir);
			try {
				Outcome outcome = importFolder(dir, zoneOf(spaces, base, dir), dryRun);
				report._lines.add(path + ": " + outcome._line);
				if (outcome._imported) {
					report._imported++;
				} else {
					report._skipped++;
				}
			} catch (Failed ex) {
				report._lines.add(path + ": failed, " + ex.getMessage());
				report._failed++;
			}
		}
		String totals = report._imported + " album(s) of the first VAlbum below '" + spell(base, start) + "', "
			+ report._skipped + " folder(s) left alone, " + report._failed + " failed";
		report._summary = dryRun ? "Dry run: would import " + totals + "; nothing was changed." : "Imported " + totals + ".";
		return report;
	}

	/** The folders at and below the given one that hold an <code>index.xml</code>, by their paths. */
	private static List<Path> folders(Path start) throws IOException {
		List<Path> result = new ArrayList<>();
		Files.walkFileTree(start, new SimpleFileVisitor<Path>() {
			@Override
			public FileVisitResult preVisitDirectory(Path dir, BasicFileAttributes attrs) {
				// The server's own folders (.valbum, .vacache) and the litter of other systems.
				if (!dir.equals(start) && LibraryFiles.isIgnored(dir.getFileName().toString())) {
					return FileVisitResult.SKIP_SUBTREE;
				}
				if (Files.isRegularFile(dir.resolve(XML_NAME), LinkOption.NOFOLLOW_LINKS)) {
					result.add(dir);
				}
				return FileVisitResult.CONTINUE;
			}

			@Override
			public FileVisitResult visitFileFailed(Path file, IOException exc) {
				return FileVisitResult.CONTINUE;
			}
		});
		Collections.sort(result);
		return result;
	}

	/** What became of one folder. */
	private static final class Outcome {
		final boolean _imported;

		final String _line;

		Outcome(boolean imported, String line) {
			_imported = imported;
			_line = line;
		}
	}

	private static Outcome importFolder(Path dir, ZoneId zone, boolean dryRun) throws Failed {
		List<Path> media = media(dir);
		if (media.isEmpty()) {
			return new Outcome(false, "left alone, no photo beside its index.xml");
		}
		Path xml = dir.resolve(XML_NAME);
		Document document;
		try {
			document = parse(Files.readAllBytes(xml));
		} catch (IOException | SAXException ex) {
			throw new Failed("index.xml cannot be read (" + ex.getMessage() + ")");
		}
		Element root = document.getDocumentElement();
		if (root == null || !NAMESPACE.equals(root.getNamespaceURI()) || !"album".equals(root.getLocalName())) {
			return new Outcome(false, "left alone, its index.xml is not one of the first VAlbum");
		}
		OldAlbum old = OldAlbum.read(root);

		AlbumInfo album;
		try {
			album = build(dir, media, zone);
		} catch (IOException | RuntimeException ex) {
			throw new Failed("its photos cannot be read (" + ex.getMessage() + ")");
		}

		Mapping mapping = new Mapping(dir, old);
		mapping.apply(album);

		Path json = dir.resolve(INDEX_JSON);
		boolean replaces = Files.exists(json, LinkOption.NOFOLLOW_LINKS);
		Path kept = replaces ? free(dir, BEFORE_IMPORT_NAME) : null;
		Path imported = free(dir, IMPORTED_NAME);

		if (!dryRun) {
			try {
				byte[] contents = ImageServlet.sidecarOf(album);
				if (replaces) {
					Files.move(json, kept);
				}
				ImageServlet.storeSidecar(dir.toFile(), contents);
				if (!Files.isRegularFile(json)) {
					throw new IOException("index.json was not written");
				}
				Files.move(xml, imported);
			} catch (IOException | RuntimeException ex) {
				throw new Failed("cannot be written (" + ex.getMessage() + ")");
			}
		}

		return new Outcome(true, mapping.line(old, replaces ? kept.getFileName().toString() : null));
	}

	/** The photographs and videos of the given folder, as the server sees them. */
	private static List<Path> media(Path dir) throws Failed {
		List<Path> result = new ArrayList<>();
		try (DirectoryStream<Path> entries = Files.newDirectoryStream(dir)) {
			for (Path entry : entries) {
				if (ResourceCache.isImage(entry.toFile())) {
					result.add(entry);
				}
			}
		} catch (IOException ex) {
			throw new Failed("the folder cannot be listed (" + ex.getMessage() + ")");
		}
		Collections.sort(result);
		return result;
	}

	/**
	 * The given name in the given folder, or the first of <code>name.1</code>,
	 * <code>name.2</code>, &hellip; that is free: nothing is ever written over.
	 */
	private static Path free(Path dir, String name) {
		Path result = dir.resolve(name);
		for (int n = 1; Files.exists(result, LinkOption.NOFOLLOW_LINKS); n++) {
			result = dir.resolve(name + "." + n);
		}
		return result;
	}

	// --- The album as the server builds a new one. ---

	/**
	 * The album the server builds from the given files of the given folder where it has no sidecar,
	 * by the loader's own path, see the class comment.
	 */
	private static AlbumInfo build(Path dir, List<Path> media, ZoneId zone) throws IOException {
		Path scratch = Files.createTempDirectory("valbum1-import");
		try {
			Path name = dir.getFileName();
			Path view = scratch.resolve(name == null ? "album" : name.toString());
			Files.createDirectory(view);
			for (Path file : media) {
				Files.createSymbolicLink(view.resolve(file.getFileName().toString()), file.toAbsolutePath());
			}
			// Who uploaded what, which also limits what came through a share link, see #53 and #214.
			Path hashes = dir.resolve(HashCache.FILE_NAME);
			if (Files.isRegularFile(hashes)) {
				Files.createSymbolicLink(view.resolve(HashCache.FILE_NAME), hashes.toAbsolutePath());
			}
			ResourceCache cache = new ResourceCache(ImageData.Analysis.NONE, zone);
			try {
				Resource resource = cache.lookup(new PathInfo(scratch, scratch.relativize(view)));
				if (!(resource instanceof AlbumInfo)) {
					throw new IOException("no album was made of them");
				}
				AlbumInfo album = (AlbumInfo) resource;
				if (album.isPreparing()) {
					throw new IOException("not every file was analysed");
				}
				return album;
			} finally {
				cache.close();
			}
		} finally {
			deleteScratch(scratch);
		}
	}

	/** Deletes the scratch folder: its links, never what they point to. */
	private static void deleteScratch(Path scratch) throws IOException {
		try (Stream<Path> files = Files.walk(scratch)) {
			for (Path file : (Iterable<Path>) files.sorted(Comparator.reverseOrder())::iterator) {
				Files.deleteIfExists(file);
			}
		}
	}

	/** The spaces of the server, decided as {@link de.haumacher.imageServer.auth.Spaces} does. */
	private static List<Path> spaces(Path base, SpaceMode forced) throws IOException {
		List<Path> roots = new ArrayList<>();
		try (DirectoryStream<Path> entries = Files.newDirectoryStream(base)) {
			for (Path entry : entries) {
				String name = entry.getFileName().toString();
				if (!UserStore.isServerEntry(name) && Files.isDirectory(entry) && SpaceStore.isSpace(entry)) {
					roots.add(entry);
				}
			}
		}
		Collections.sort(roots);
		SpaceMode mode = forced != null ? forced : (roots.isEmpty() ? SpaceMode.SINGLE : SpaceMode.MULTI);
		return mode == SpaceMode.SINGLE ? List.of(base) : roots;
	}

	/** The zone of the space the given folder lies in, the server's where it lies in none. */
	private static ZoneId zoneOf(List<Path> spaces, Path base, Path dir) throws Failed {
		for (Path root : spaces) {
			if (dir.startsWith(root)) {
				try {
					return SpaceStore.load(root, root.equals(base) ? "" : root.getFileName().toString()).getZone();
				} catch (IOException ex) {
					throw new Failed("the settings of its space cannot be read (" + ex.getMessage() + ")");
				}
			}
		}
		return null;
	}

	// --- Reading the XML. ---

	/** The parsed document, read with the encoding rule of the class comment. */
	static Document parse(byte[] bytes) throws IOException, SAXException {
		DocumentBuilder builder;
		try {
			builder = factory().newDocumentBuilder();
		} catch (ParserConfigurationException ex) {
			throw new IOException("No XML parser: " + ex.getMessage(), ex);
		}
		// Nothing is ever read from outside the file.
		builder.setEntityResolver((publicId, systemId) -> new InputSource(new StringReader("")));
		// The reason goes into the report, not onto the console.
		builder.setErrorHandler(new org.xml.sax.ErrorHandler() {
			@Override
			public void warning(org.xml.sax.SAXParseException exception) {
				// Nothing to say.
			}

			@Override
			public void error(org.xml.sax.SAXParseException exception) throws SAXException {
				throw exception;
			}

			@Override
			public void fatalError(org.xml.sax.SAXParseException exception) throws SAXException {
				throw exception;
			}
		});
		return builder.parse(source(bytes));
	}

	private static DocumentBuilderFactory factory() throws ParserConfigurationException {
		DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
		factory.setNamespaceAware(true);
		factory.setValidating(false);
		factory.setXIncludeAware(false);
		factory.setExpandEntityReferences(false);
		factory.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
		factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
		factory.setFeature("http://xml.org/sax/features/external-general-entities", false);
		factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
		factory.setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false);
		factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
		factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_SCHEMA, "");
		return factory;
	}

	/**
	 * What the parser reads: the bytes themselves where they declare their encoding (or start with
	 * the mark of UTF-16), so the parser follows the declaration; else the text decoded as UTF-8,
	 * or as ISO-8859-1 where the bytes are no valid UTF-8.
	 */
	static InputSource source(byte[] bytes) {
		if (declaresEncoding(bytes) || isUtf16(bytes)) {
			return new InputSource(new ByteArrayInputStream(bytes));
		}
		String text;
		try {
			text = StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
				.onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
		} catch (CharacterCodingException ex) {
			text = new String(bytes, StandardCharsets.ISO_8859_1);
		}
		if (text.startsWith("\uFEFF")) {
			text = text.substring(1);
		}
		return new InputSource(new StringReader(text));
	}

	private static boolean declaresEncoding(byte[] bytes) {
		int offset = bytes.length >= 3 && (bytes[0] & 0xFF) == 0xEF && (bytes[1] & 0xFF) == 0xBB
			&& (bytes[2] & 0xFF) == 0xBF ? 3 : 0;
		String head = new String(bytes, offset, Math.min(bytes.length - offset, 512), StandardCharsets.ISO_8859_1);
		int end = head.indexOf("?>");
		if (!head.startsWith("<?xml") || end < 0) {
			return false;
		}
		Matcher matcher = DECLARED_ENCODING.matcher(head.substring(0, end));
		return matcher.find();
	}

	private static boolean isUtf16(byte[] bytes) {
		if (bytes.length < 2) {
			return false;
		}
		int first = bytes[0] & 0xFF;
		int second = bytes[1] & 0xFF;
		return (first == 0xFE && second == 0xFF) || (first == 0xFF && second == 0xFE) || (first == 0 && second == '<')
			|| (first == '<' && second == 0);
	}

	/** One <code>picture</code> of the old album. */
	private static final class OldPicture {
		String _src;

		String _description;

		String _quality;

		String _privacy;

		String _rotate;

		/** The region: x, y, w, h as written, <code>null</code> for none. */
		String[] _region;

		/** Where the region was found, for the report: <code>region</code> or <code>display</code>. */
		String _regionSource;

		String _clockAdjustment;

		/** What is ignored of this picture, already spelled for the report. */
		final List<String> _ignored = new ArrayList<>();
	}

	/** What the old album says. */
	private static final class OldAlbum {
		String _title;

		String _subtitle;

		final List<OldPicture> _pictures = new ArrayList<>();

		int _views;

		final List<String> _settings = new ArrayList<>();

		/** What is ignored of the album itself, already spelled for the report. */
		final List<String> _ignored = new ArrayList<>();

		static OldAlbum read(Element root) {
			OldAlbum result = new OldAlbum();
			NamedNodeMap attributes = root.getAttributes();
			for (int n = 0; n < attributes.getLength(); n++) {
				Attr attribute = (Attr) attributes.item(n);
				if (isDeclaration(attribute)) {
					continue;
				}
				result._settings.add(attribute.getName());
			}
			Collections.sort(result._settings);
			for (Element child : children(root)) {
				switch (known(child)) {
					case "title":
						result._title = child.getTextContent().trim();
						break;
					case "subtitle":
						result._subtitle = child.getTextContent().trim();
						break;
					case "picture":
						result._pictures.add(picture(child, result));
						break;
					case "view":
						result._views++;
						break;
					default:
						result._ignored.add("element <" + child.getTagName() + ">");
						break;
				}
			}
			return result;
		}

		private static OldPicture picture(Element element, OldAlbum album) {
			OldPicture result = new OldPicture();
			result._src = element.hasAttribute("src") ? element.getAttribute("src") : null;
			String label = result._src == null ? "a picture without src" : result._src;
			unknownAttributes(element, result._ignored, Set.of("src"));
			for (Element child : children(element)) {
				switch (known(child)) {
					case "info":
					case "exif":
						// The old program's cache of what the file says: read from the file anew.
						break;
					case "exif-override":
						unknownAttributes(child, result._ignored, Set.of("clock-adjustment"));
						if (child.hasAttribute("clock-adjustment")) {
							result._clockAdjustment = child.getAttribute("clock-adjustment");
						}
						break;
					case "display":
						display(child, result);
						break;
					case "description":
						if (result._description != null) {
							result._ignored.add("a second <description>");
							break;
						}
						unknownAttributes(child, result._ignored, Set.of("quality", "privacy"));
						result._description = child.getTextContent();
						if (child.hasAttribute("quality")) {
							result._quality = child.getAttribute("quality");
						}
						if (child.hasAttribute("privacy")) {
							result._privacy = child.getAttribute("privacy");
						}
						for (Element markup : children(child)) {
							result._ignored.add("markup <" + markup.getTagName() + "> in the description");
						}
						break;
					default:
						result._ignored.add("element <" + child.getTagName() + ">");
						break;
				}
			}
			if (result._src == null) {
				album._ignored.add(label);
			}
			return result;
		}

		private static void display(Element display, OldPicture picture) {
			unknownAttributes(display, picture._ignored, Set.of("last-modified", "x", "y", "w", "h"));
			boolean oldShape = display.hasAttribute("x") || display.hasAttribute("y") || display.hasAttribute("w")
				|| display.hasAttribute("h");
			Element region = null;
			for (Element child : children(display)) {
				switch (known(child)) {
					case "transform":
						unknownAttributes(child, picture._ignored, Set.of("rotate"));
						if (child.hasAttribute("rotate")) {
							picture._rotate = child.getAttribute("rotate");
						}
						break;
					case "region":
						if (region != null) {
							picture._ignored.add("a second <region>");
							break;
						}
						region = child;
						break;
					default:
						picture._ignored.add("element <" + child.getTagName() + "> in <display>");
						break;
				}
			}
			if (region != null) {
				unknownAttributes(region, picture._ignored, Set.of("x", "y", "w", "h", "fixed-ratio"));
				picture._region = box(region);
				picture._regionSource = "region";
				if (oldShape) {
					picture._ignored.add("display x/y/w/h beside a <region>");
				}
			} else if (oldShape) {
				picture._region = box(display);
				picture._regionSource = "display";
			}
		}

		private static String[] box(Element element) {
			return new String[] { element.getAttribute("x"), element.getAttribute("y"), element.getAttribute("w"),
				element.getAttribute("h") };
		}

		private static void unknownAttributes(Element element, List<String> ignored, Set<String> known) {
			NamedNodeMap attributes = element.getAttributes();
			for (int n = 0; n < attributes.getLength(); n++) {
				Attr attribute = (Attr) attributes.item(n);
				if (isDeclaration(attribute)) {
					continue;
				}
				if (attribute.getNamespaceURI() == null && known.contains(attribute.getName())) {
					continue;
				}
				ignored.add(element.getTagName() + " " + attribute.getName() + "=\"" + attribute.getValue() + "\"");
			}
		}

		private static boolean isDeclaration(Attr attribute) {
			return XMLConstants.XMLNS_ATTRIBUTE_NS_URI.equals(attribute.getNamespaceURI())
				|| XSI.equals(attribute.getNamespaceURI());
		}

		/** The local name of an element of the old namespace, empty for any other element. */
		private static String known(Element element) {
			return NAMESPACE.equals(element.getNamespaceURI()) ? element.getLocalName() : "";
		}

		private static List<Element> children(Element parent) {
			List<Element> result = new ArrayList<>();
			NodeList nodes = parent.getChildNodes();
			for (int n = 0; n < nodes.getLength(); n++) {
				Node node = nodes.item(n);
				if (node.getNodeType() == Node.ELEMENT_NODE) {
					result.add((Element) node);
				}
			}
			return result;
		}
	}

	// --- The mapping. ---

	/**
	 * The orientation to store for a photograph the old program turned by the given number of
	 * degrees in all, whose EXIF orientation code is the given one.
	 *
	 * <p>
	 * Composed in the server's own orientation algebra ({@link Orientations}), where the two senses
	 * of the constants differ (see {@link Crops}): as an EXIF code, {@link Orientations#rotL} turns
	 * a quarter clockwise (code 6 is {@link Orientation#ROT_L}, the camera held turned right), and
	 * as the stored orientation, {@link Orientations#rotR} turns a quarter clockwise (what the app's
	 * "turn right" applies). The EXIF code is counted out in clockwise quarter turns; then the old
	 * total is turned right and the EXIF part turned back left.
	 * </p>
	 *
	 * @param degrees
	 *        The old <code>rotate</code>, a multiple of 90, negative ones included (the old program
	 *        computed <code>(rotate + angle) % 360</code> in Java).
	 * @param exifCode
	 *        The EXIF orientation code as the analysis reads it, {@link ImageData#orientationCode}.
	 * @return <code>null</code> where the EXIF orientation is a mirror image, which the old rule
	 *         says nothing about.
	 */
	static Orientation storedOrientation(int degrees, int exifCode) {
		Orientation exif = Orientations.fromCode(exifCode);
		int exifQuarters = -1;
		Orientation turned = Orientation.IDENTITY;
		for (int n = 0; n < 4; n++) {
			if (turned == exif) {
				exifQuarters = n;
				break;
			}
			turned = Orientations.rotL(turned);
		}
		if (exifQuarters < 0) {
			return null;
		}
		Orientation result = Orientation.IDENTITY;
		for (int n = Math.floorMod(degrees / 90, 4); n > 0; n--) {
			result = Orientations.rotR(result);
		}
		for (int n = exifQuarters; n > 0; n--) {
			result = Orientations.rotL(result);
		}
		return result;
	}

	/** Puts the values of an old album onto a new one and counts what happened. */
	private static final class Mapping {
		private final Path _dir;

		private final OldAlbum _old;

		int _taken;

		final List<String> _missing = new ArrayList<>();

		final List<String> _unlisted = new ArrayList<>();

		final List<String> _ignored = new ArrayList<>();

		Mapping(Path dir, OldAlbum old) {
			_dir = dir;
			_old = old;
		}

		void apply(AlbumInfo album) {
			if (_old._title != null && !_old._title.isEmpty()) {
				album.setTitle(_old._title);
			}
			if (_old._subtitle != null && !_old._subtitle.isEmpty()) {
				album.setSubTitle(_old._subtitle);
			}
			for (String ignored : _old._ignored) {
				_ignored.add("album: " + ignored);
			}

			Map<String, ImagePart> byName = new HashMap<>();
			Map<String, List<ImagePart>> byLowerName = new HashMap<>();
			for (AlbumPart part : album.getParts()) {
				if (part instanceof ImagePart) {
					ImagePart image = (ImagePart) part;
					index(byName, byLowerName, image.getName(), image);
					if (image.getRaw() != null && !image.getRaw().isEmpty()) {
						index(byName, byLowerName, image.getRaw(), image);
					}
				}
			}

			List<AlbumPart> order = new ArrayList<>();
			Set<ImagePart> claimed = Collections.newSetFromMap(new IdentityHashMap<>());
			Set<String> seen = new HashSet<>();
			for (OldPicture picture : _old._pictures) {
				if (picture._src == null) {
					continue;
				}
				if (!seen.add(picture._src)) {
					_ignored.add(picture._src + ": listed twice");
					continue;
				}
				ImagePart image = byName.get(picture._src);
				if (image == null) {
					List<ImagePart> candidates = byLowerName.get(picture._src.toLowerCase(Locale.ROOT));
					if (candidates != null && candidates.size() == 1) {
						image = candidates.get(0);
					}
				}
				if (image == null) {
					_missing.add(picture._src);
					continue;
				}
				if (!claimed.add(image)) {
					_ignored.add(picture._src + ": the same photograph as one listed before");
					continue;
				}
				take(picture, image);
				order.add(image);
				_taken++;
			}
			for (AlbumPart part : album.getParts()) {
				if (part instanceof ImagePart && claimed.contains(part)) {
					continue;
				}
				order.add(part);
				_unlisted.add(part instanceof ImagePart ? ((ImagePart) part).getName() : "a group");
			}
			album.setParts(order);
			UpdateTransient.updateTransient(album);
		}

		private static void index(Map<String, ImagePart> byName, Map<String, List<ImagePart>> byLowerName,
				String name, ImagePart image) {
			byName.putIfAbsent(name, image);
			List<ImagePart> list = byLowerName.computeIfAbsent(name.toLowerCase(Locale.ROOT), x -> new ArrayList<>());
			if (!list.contains(image)) {
				list.add(image);
			}
		}

		private void take(OldPicture picture, ImagePart image) {
			String name = picture._src;
			for (String ignored : picture._ignored) {
				_ignored.add(name + ": " + ignored);
			}

			if (picture._description != null) {
				String text = BLANKS.matcher(picture._description.trim()).replaceAll(" ");
				if (!text.isEmpty()) {
					image.setComment(text);
				}
			}
			if (picture._quality != null) {
				Integer quality = number(picture._quality, -2, 2);
				if (quality == null) {
					_ignored.add(name + ": quality=\"" + picture._quality + "\"");
				} else {
					image.setRating(quality.intValue());
				}
			}
			if (picture._privacy != null) {
				Integer privacy = number(picture._privacy, 0, 2);
				if (privacy == null) {
					_ignored.add(name + ": privacy=\"" + picture._privacy + "\"");
				} else {
					image.setPrivacy(privacy.intValue());
				}
			}
			if (picture._clockAdjustment != null) {
				try {
					image.setDate(image.getDate() + Long.parseLong(picture._clockAdjustment.trim()));
				} catch (NumberFormatException ex) {
					_ignored.add(name + ": clock-adjustment=\"" + picture._clockAdjustment + "\"");
				}
			}

			boolean turned = true;
			if (picture._rotate != null) {
				turned = rotate(picture, image);
			}
			if (picture._region != null) {
				String spelled = picture._regionSource + " x=\"" + picture._region[0] + "\" y=\"" + picture._region[1]
					+ "\" w=\"" + picture._region[2] + "\" h=\"" + picture._region[3] + "\"";
				if (!turned) {
					_ignored.add(name + ": " + spelled + " (its rotation is ignored)");
				} else {
					crop(name, spelled, picture._region, image);
				}
			}
		}

		/** Takes over the rotation; whether the photograph now looks as it did. */
		private boolean rotate(OldPicture picture, ImagePart image) {
			String name = picture._src;
			String spelled = "rotate=\"" + picture._rotate + "\"";
			int degrees;
			try {
				degrees = Integer.parseInt(picture._rotate.trim());
			} catch (NumberFormatException ex) {
				_ignored.add(name + ": " + spelled);
				return false;
			}
			if (degrees % 90 != 0) {
				_ignored.add(name + ": " + spelled + " (no quarter turn)");
				return false;
			}
			int code;
			try {
				code = exifCode(_dir.resolve(image.getName()).toFile(), image);
			} catch (Unknown ex) {
				if (Math.floorMod(degrees, 360) == 0) {
					// No turn for a file whose orientation the rule cannot read (a video, a broken
					// file): it stays as the analysis shows it, which is no turn either.
					return true;
				}
				_ignored.add(name + ": " + spelled + " (" + ex.getMessage() + ")");
				return false;
			}
			Orientation stored = storedOrientation(degrees, code);
			if (stored == null) {
				_ignored.add(name + ": " + spelled + " (the file is mirrored by its EXIF orientation " + code + ")");
				return false;
			}
			image.setOrientation(stored);
			return true;
		}

		private void crop(String name, String spelled, String[] region, ImagePart image) {
			double x;
			double y;
			double w;
			double h;
			try {
				x = Double.parseDouble(region[0].trim());
				y = Double.parseDouble(region[1].trim());
				w = Double.parseDouble(region[2].trim());
				h = Double.parseDouble(region[3].trim());
			} catch (NumberFormatException ex) {
				_ignored.add(name + ": " + spelled);
				return;
			}
			if (!Double.isFinite(x) || !Double.isFinite(y) || !(w > 0) || !(h > 0) || Double.isInfinite(w)
				|| Double.isInfinite(h)) {
				_ignored.add(name + ": " + spelled + " (no positive width and height)");
				return;
			}
			// The pixels of the rotated picture, which is the picture shown today: the file upright
			// and the stored orientation applied, see Crops.
			Orientation orientation = image.getOrientation();
			double shownWidth = Orientations.width(orientation, (double) image.getWidth(), (double) image.getHeight());
			double shownHeight = Orientations.height(orientation, (double) image.getWidth(), (double) image.getHeight());
			if (!(shownWidth > 0) || !(shownHeight > 0)) {
				_ignored.add(name + ": " + spelled + " (the size of the photo is not known)");
				return;
			}
			Crop wanted = Crop.create().setX(x / shownWidth).setY(y / shownHeight).setW(w / shownWidth)
				.setH(h / shownHeight);
			Crop crop = Crops.clamped(wanted);
			if (Math.abs(crop.getX() - wanted.getX()) > Crops.TOLERANCE
				|| Math.abs(crop.getY() - wanted.getY()) > Crops.TOLERANCE
				|| Math.abs(crop.getW() - wanted.getW()) > Crops.TOLERANCE
				|| Math.abs(crop.getH() - wanted.getH()) > Crops.TOLERANCE) {
				_ignored.add(name + ": " + spelled + " reaches over the picture, clamped");
			}
			image.setCrop(Crops.isWhole(crop) ? null : crop);
		}

		/** The report line, without the path. */
		String line(OldAlbum old, String kept) {
			StringBuilder result = new StringBuilder();
			result.append(_taken).append(" picture(s) taken over");
			result.append(", ").append(_unlisted.size()).append(" file(s) not listed")
				.append(_unlisted.isEmpty() ? "" : " (appended: " + String.join(", ", _unlisted) + ")");
			result.append(", ").append(_missing.size()).append(" picture(s) missing")
				.append(_missing.isEmpty() ? "" : " (" + String.join(", ", _missing) + ")");
			result.append(", ").append(_ignored.size()).append(" value(s) ignored")
				.append(_ignored.isEmpty() ? "" : " (" + String.join("; ", _ignored) + ")");
			result.append(", ").append(old._views).append(" view(s) dropped");
			if (!old._settings.isEmpty()) {
				result.append(", settings dropped (").append(String.join(", ", old._settings)).append(")");
			}
			result.append(kept == null ? ", no index.json before" : ", index.json replaced (kept as " + kept + ")");
			return result.toString();
		}
	}

	/** A value the rule says nothing about. */
	private static final class Unknown extends Exception {
		private static final long serialVersionUID = 1L;

		Unknown(String message) {
			super(message);
		}
	}

	/**
	 * The EXIF orientation code of the given photograph as the analysis reads it: from the EXIF of a
	 * JPEG, a WebP and a raw ({@link ImageData#orientationCode}), <code>1</code> for a PNG and a GIF,
	 * which the analysis never turns.
	 *
	 * @throws Unknown
	 *         For a video, a HEIC/AVIF/JPEG XL (which the old program never knew), a broken file and
	 *         a file whose metadata cannot be read.
	 */
	private static int exifCode(File file, ImagePart image) throws Unknown {
		if (image.getKind() != ImageKind.IMAGE) {
			throw new Unknown("a video");
		}
		if (image.getBroken() != null && !image.getBroken().isEmpty()) {
			throw new Unknown("the file cannot be read");
		}
		if (CodedPictures.handles(file)) {
			throw new Unknown("a format the first VAlbum did not know");
		}
		try {
			Metadata metadata = ImageData.readMetadata(file);
			if (metadata.getFirstDirectoryOfType(PngDirectory.class) != null
				|| metadata.getFirstDirectoryOfType(GifHeaderDirectory.class) != null) {
				return 1;
			}
			int code = ImageData.orientationCode(metadata);
			if (code < 0 || code > 8) {
				throw new Unknown("the EXIF orientation " + code + " of the file");
			}
			return code == 0 ? 1 : code;
		} catch (Unknown ex) {
			throw ex;
		} catch (Exception ex) {
			throw new Unknown("the orientation of the file cannot be read: " + ex.getMessage());
		}
	}

	/** The given value as a whole number in the given range, <code>null</code> where it is none. */
	private static Integer number(String value, int min, int max) {
		try {
			int result = Integer.parseInt(value.trim());
			return result < min || result > max ? null : Integer.valueOf(result);
		} catch (NumberFormatException ex) {
			return null;
		}
	}

	/** The given folder as a path below the base folder, with forward slashes; "." for the base. */
	private static String spell(Path base, Path dir) {
		String result = base.relativize(dir).toString().replace(File.separatorChar, '/');
		return result.isEmpty() ? "." : result;
	}
}
