/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.auth.Privacy;
import de.haumacher.imageServer.cache.AnalysisRecord;
import de.haumacher.imageServer.cache.ResourceCache;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.FolderInfo;
import de.haumacher.imageServer.shared.model.FolderKind;
import de.haumacher.imageServer.shared.model.FolderMatch;
import de.haumacher.imageServer.shared.model.FolderMatches;
import de.haumacher.imageServer.shared.model.FolderResource;
import de.haumacher.imageServer.shared.model.ImageGroup;
import de.haumacher.imageServer.shared.model.ImagePart;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.text.Normalizer;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.Deque;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.logging.Level;
import java.util.logging.Logger;
import java.util.regex.Pattern;

/**
 * The search field of the folder picker, see issue #261: the albums and folders below a folder whose
 * title, folder name or date matches what was typed.
 *
 * <p>
 * Every folder is described exactly as the listing above it describes its tile
 * ({@link ResourceCache#folderInfo(File)}): from its sidecar, its name and what the background
 * recorded of it, and <b>no image is opened</b>. A folder the background has not recorded yet is
 * described by its name, so nothing here waits for an index and nothing false is said: a folder
 * without a sidecar and without a record holding no file is a folder of folders, not an album.
 * </p>
 *
 * <h2>Freshness</h2>
 *
 * <p>
 * The descriptions are kept in memory; nothing is written. Once the background of the space runs
 * ({@link #start(File)}, issue #329), a query reads them from memory alone and touches the disk
 * only for a folder it has never seen or one it was told has changed: by the server's own writes
 * and the background's watches, through {@link ResourceCache.Changes} ({@link #changed(File)},
 * {@link #changedTree(File)}). What neither sees (a change behind the server's back where no watch
 * reaches) is found by a walk in the background comparing the modification times of every folder,
 * its <code>index.json</code> and its analysis record: started with the server, then at most once a
 * {@link #REFRESH_MILLIS minute} while queries arrive, never inside a query. A query arriving
 * during that first walk reads what the walk has not reached yet itself, waiting for nothing.
 * </p>
 *
 * <p>
 * Without a background (the tests, the offline tools) nobody tells the finder anything, so every
 * query compares those modification times itself, as the {@link ResourceCache} then records a
 * folder on the request, see <code>faq/folder-finder-freshness.md</code>.
 * </p>
 *
 * <h2>Matching</h2>
 *
 * <p>
 * The text is cut into words at blanks, compared ignoring case and accents. Every word must match
 * the folder: its title, its subtitle, its folder name or &mdash; for a folder that happened on a
 * day &mdash; its date written <code>yyyy-MM-dd</code> (so <code>2024</code> and
 * <code>2024-05</code> find May 2024), or the names and titles of the folders above it (so
 * <code>2024 Rom</code> finds the album <code>Rom</code> in the folder <code>2024</code>).
 * </p>
 *
 * <h2>Order</h2>
 *
 * <p>
 * The folder's weakest word decides how well it matches: the start of a word of its own (or of its
 * date) before a piece inside one, and both before a word that only a folder above it carries. Equal
 * matches are ordered newest first, the undated behind them, then by path.
 * </p>
 */
public final class FolderFinder implements ResourceCache.Changes {

	private static final Logger LOG = Logger.getLogger(FolderFinder.class.getName());

	/**
	 * How long after the start of one background walk a query starts the next one at the earliest,
	 * see the class comment.
	 */
	public static final long REFRESH_MILLIS = 60_000;

	/**
	 * Every access of the finder to the disk, so that a test can count it, see issue #329: a query
	 * that nothing changed for reaches none of these.
	 */
	interface Disk {
		/** The modification time of the given file, <code>0</code> where there is none. */
		long modified(File file);

		/** The entries of the given folder, <code>null</code> where it is no folder (any more). */
		File[] list(File dir);

		/** The folder's tile as the listing above it shows it, see {@link ResourceCache#folderInfo(File)}. */
		FolderInfo tile(File dir);

		/** Whether the background recorded the folder, see {@link AnalysisRecord}. */
		boolean recorded(File dir);

		/** The time the album in the folder spans, see {@link FolderFinder#span(File, FolderInfo)}. */
		long[] span(File dir, FolderInfo tile);

		/** The disk itself. */
		Disk FILES = new Disk() {
			@Override
			public long modified(File file) {
				try {
					return Files.getLastModifiedTime(file.toPath()).to(TimeUnit.NANOSECONDS);
				} catch (IOException ex) {
					return 0L;
				}
			}

			@Override
			public File[] list(File dir) {
				return dir.listFiles();
			}

			@Override
			public FolderInfo tile(File dir) {
				return ResourceCache.folderInfo(dir);
			}

			@Override
			public boolean recorded(File dir) {
				return AnalysisRecord.read(dir) != null;
			}

			@Override
			public long[] span(File dir, FolderInfo tile) {
				return FolderFinder.span(dir, tile);
			}
		};
	}

	/** How many matches are answered where the request does not say. */
	public static final int DEFAULT_LIMIT = 50;

	/** How many matches are answered at most, whatever the request says. */
	public static final int MAX_LIMIT = 200;

	/** A word starts a word of the folder's own, or its date. */
	static final int PREFIX = 3;

	/** A word is a piece of the folder's own title, name or date. */
	static final int INSIDE = 2;

	/** A word matches only a folder above. */
	static final int ABOVE = 1;

	/** No match. */
	static final int NONE = 0;

	private static final Pattern MARKS = Pattern.compile("\\p{M}+");

	private static final Pattern NON_WORD = Pattern.compile("[^\\p{L}\\p{N}]+");

	private static final Pattern BLANKS = Pattern.compile("\\s+");

	private static final String[] NO_NAMES = new String[0];

	/** What is known of one folder, see the class comment. */
	private static final class Known {
		final long _folderStamp;

		final long _sidecarStamp;

		final long _recordStamp;

		/** The tile, without a picture. */
		final FolderInfo _tile;

		/** The subfolders that are part of the library, sorted. */
		final String[] _children;

		/** What the folder's own words are matched against, normalised. */
		final String _own;

		/** The words of {@link #_own}. */
		final String[] _words;

		/** The date, <code>yyyy-MM-dd</code>, empty for a folder that did not happen on a day. */
		final String _date;

		/**
		 * The time the album spans, see {@link #span(File)}: read on first demand, <code>null</code>
		 * before.
		 */
		private volatile long[] _span;

		/**
		 * Whether the finder was told that the folder changed since it was read (see
		 * {@link FolderFinder#changed(File)}): the next query reads it again.
		 */
		volatile boolean _stale;

		Known(long folderStamp, long sidecarStamp, long recordStamp, FolderInfo tile, String[] children) {
			_folderStamp = folderStamp;
			_sidecarStamp = sidecarStamp;
			_recordStamp = recordStamp;
			_tile = tile;
			_children = children;
			_own = normalize(tile.getTitle() + " " + tile.getSubTitle() + " " + tile.getName());
			_words = words(_own);
			_date = hasDate(tile) ? LocalDate.ofInstant(Instant.ofEpochMilli(tile.getEffectiveDate()),
				ZoneId.systemDefault()).toString() : "";
		}

		/**
		 * The time the album spans, <code>{first, last}</code> in milliseconds since the epoch,
		 * <code>{0, 0}</code> where nothing says: its date and the days of its photographs, see
		 * {@link FolderFinder#span(File, FolderInfo)}.
		 *
		 * <p>
		 * Read once: by the background walk (issue #329), else on first demand. The description is
		 * replaced as a whole where its folder, sidecar or record changes, so this goes with it.
		 * </p>
		 */
		long[] span(Disk disk, File dir) {
			long[] result = _span;
			if (result == null) {
				result = disk.span(dir, _tile);
				_span = result;
			}
			return result;
		}

		/** Whether the given modification times are the ones this was read with. */
		boolean stampedAs(long[] stamps) {
			return _folderStamp == stamps[0] && _sidecarStamp == stamps[1] && _recordStamp == stamps[2];
		}

		/** Whether anything below this folder is a folder of the library: not below a collection or a saved search. */
		boolean descends() {
			FolderKind kind = _tile.getKind();
			return kind != FolderKind.COLLECTION && kind != FolderKind.SEARCH;
		}
	}

	/** By the absolute path of the folder. */
	private final Map<String, Known> _known = new ConcurrentHashMap<>();

	/**
	 * Counts the changes the finder was told of: a folder read while one arrives may have been read
	 * before it, and is read again by the next query, see {@link #read(File, String, Known, long, long[])}.
	 */
	private final AtomicLong _changes = new AtomicLong();

	private volatile Disk _disk = Disk.FILES;

	/**
	 * The root of the space once the background keeps the finder current, see {@link #start(File)};
	 * <code>null</code> before: then every query compares the modification times itself.
	 */
	private volatile File _root;

	/** See {@link #REFRESH_MILLIS}; for the tests. */
	private volatile long _refreshMillis = REFRESH_MILLIS;

	/** When the last background walk started, in milliseconds since the epoch. */
	private volatile long _lastWalk;

	/** Whether a background walk is under way or waiting to run. */
	private final AtomicBoolean _walking = new AtomicBoolean();

	/** The thread of the background walks; guarded by this. */
	private ExecutorService _background;

	/** The last background walk started, for the tests; guarded by this. */
	private Future<?> _walk;

	/**
	 * The folders below the given folder that match the given text, the best first.
	 *
	 * @param scope
	 *        The folder to look below; itself is no match.
	 * @param text
	 *        What was typed; blank for nothing.
	 * @param limit
	 *        How many matches to answer, see {@link #MAX_LIMIT}.
	 * @param visible
	 *        Whether the caller may see the folder at the given path: a folder they may not see is
	 *        no match, and nothing of it or below it is answered.
	 */
	public FolderMatches find(PathInfo scope, String text, int limit, Predicate<PathInfo> visible) {
		FolderMatches result = FolderMatches.create();
		String[] needles = needles(text);
		if (needles.length == 0) {
			return result;
		}
		List<Found> found = new ArrayList<>();
		Known root = known(scope.toFile());
		if (root != null) {
			walk(scope, "", root, "", needles, visible, found);
		}
		found.sort(BEST_FIRST);
		int max = Math.max(1, Math.min(limit, MAX_LIMIT));
		for (int n = 0, size = Math.min(max, found.size()); n < size; n++) {
			Found match = found.get(n);
			result.addFolder(FolderMatch.create().setPath(match._path).setFolder(copy(match._known._tile)));
		}
		result.setMore(found.size() > max);
		refreshLater();
		return result;
	}

	/**
	 * The albums below the given folder nearest to the given day, the nearest first: the target the
	 * folder picker of a move suggests, see issue #279 and the class comment.
	 *
	 * <p>
	 * An album whose time covers the day is nearest of all; otherwise the distance to the nearer end
	 * of its time decides. Equally near, the newer album comes first, then by path. An album
	 * nothing dates is never answered, nor is a folder of folders, a collection, a saved search or
	 * the inbox: photographs are moved into an album.
	 * </p>
	 *
	 * @param scope
	 *        The folder to look below; itself is no match.
	 * @param day
	 *        The day the photographs to move were taken on, in milliseconds since the epoch.
	 * @param source
	 *        The path of the album below the scope the photographs are moved out of,
	 *        <code>null</code> for none: moving there would move nothing, so it is answered only
	 *        where no other album is.
	 * @param limit
	 *        How many albums to answer, see {@link #MAX_LIMIT}.
	 * @param visible
	 *        Whether the caller may see the folder at the given path, see
	 *        {@link #find(PathInfo, String, int, Predicate)}.
	 * @param target
	 *        Whether the caller may add photographs to the album at the given path: an album they
	 *        may not is no target.
	 */
	public FolderMatches nearest(PathInfo scope, long day, String source, int limit, Predicate<PathInfo> visible,
			Predicate<PathInfo> target) {
		FolderMatches result = FolderMatches.create();
		List<Near> found = new ArrayList<>();
		Known root = known(scope.toFile());
		if (root != null) {
			collect(scope, "", root, day, visible, target, found);
		}
		found.sort(NEAREST_FIRST);
		if (source != null && found.size() > 1) {
			found.removeIf(near -> near._path.equals(source));
		}
		int max = Math.max(1, Math.min(limit, MAX_LIMIT));
		for (int n = 0, size = Math.min(max, found.size()); n < size; n++) {
			Near near = found.get(n);
			result.addFolder(FolderMatch.create().setPath(near._path).setFolder(copy(near._known._tile)));
		}
		result.setMore(found.size() > max);
		refreshLater();
		return result;
	}

	private static final class Near {
		final String _path;

		final Known _known;

		/** How far the album's time lies from the day, <code>0</code> where it covers it. */
		final long _distance;

		/** When the album begins, which decides between equally near ones: the newer first. */
		final long _start;

		Near(String path, Known known, long distance, long start) {
			_path = path;
			_known = known;
			_distance = distance;
			_start = start;
		}
	}

	/** See {@link #nearest(PathInfo, long, String, int, Predicate, Predicate)}. */
	static final Comparator<Near> NEAREST_FIRST = Comparator.comparingLong((Near near) -> near._distance)
		.thenComparing(Comparator.comparingLong((Near near) -> near._start).reversed())
		.thenComparing(near -> near._path, String.CASE_INSENSITIVE_ORDER);

	private void collect(PathInfo folder, String prefix, Known known, long day, Predicate<PathInfo> visible,
			Predicate<PathInfo> target, List<Near> found) {
		for (String name : known._children) {
			PathInfo child = folder.child(name);
			File dir = child.toFile();
			if (Inboxes.isInbox(dir)) {
				continue;
			}
			Known description = known(dir);
			if (description == null || !visible.test(child)) {
				// As in walk(...): nothing of a folder the caller may not see.
				continue;
			}
			String path = prefix + name;
			if (description._tile.getKind() == FolderKind.ALBUM) {
				long[] span = description.span(_disk, dir);
				if (span[0] > 0 && target.test(child)) {
					long distance = day < span[0] ? span[0] - day : day > span[1] ? day - span[1] : 0;
					found.add(new Near(path, description, distance, span[0]));
				}
			}
			if (description.descends()) {
				collect(child, path + "/", description, day, visible, target, found);
			}
		}
	}

	/**
	 * The time the album in the given folder spans, see {@link Known#span(File)}: from the earliest to
	 * the latest of its date and the days its photographs were taken on.
	 *
	 * <p>
	 * The photographs are those its sidecar lists and those its analysis record found besides, read
	 * from these two files and not from one image. A photograph only the owner of the space may see
	 * ({@link Privacy#PRIVATE}) does not count: the caller asking may be any member, and which album
	 * is suggested to them must not depend on what they cannot see.
	 * </p>
	 */
	static long[] span(File dir, FolderInfo tile) {
		long[] result = { 0, 0 };
		include(result, tile.getEffectiveDate());
		try {
			FolderResource sidecar = ResourceCache.readSidecar(dir);
			if (sidecar instanceof AlbumInfo) {
				for (AlbumPart part : ((AlbumInfo) sidecar).getParts()) {
					if (part instanceof ImagePart) {
						include(result, (ImagePart) part);
					} else if (part instanceof ImageGroup) {
						for (ImagePart image : ((ImageGroup) part).getImages()) {
							include(result, image);
						}
					}
				}
			}
		} catch (RuntimeException ex) {
			// A sidecar that cannot be read says nothing here: the album is dated by its tile alone.
		}
		AnalysisRecord record = AnalysisRecord.read(dir);
		if (record != null) {
			for (AnalysisRecord.Entry entry : record.entries()) {
				ImagePart part = entry.getPart();
				if (part != null) {
					include(result, part);
				}
			}
		}
		return result;
	}

	private static void include(long[] span, ImagePart image) {
		if (image.getPrivacy() < Privacy.PRIVATE) {
			include(span, image.getDate());
		}
	}

	private static void include(long[] span, long date) {
		if (date <= 0) {
			return;
		}
		if (span[0] == 0 || date < span[0]) {
			span[0] = date;
		}
		if (date > span[1]) {
			span[1] = date;
		}
	}

	private static final class Found {
		final String _path;

		final Known _known;

		final int _rank;

		Found(String path, Known known, int rank) {
			_path = path;
			_known = known;
			_rank = rank;
		}
	}

	/** See the class comment: the better match, then the newer, the undated last, then by path. */
	static final Comparator<Found> BEST_FIRST = (a, b) -> {
		if (a._rank != b._rank) {
			return Integer.compare(b._rank, a._rank);
		}
		long da = a._known._tile.getEffectiveDate();
		long db = b._known._tile.getEffectiveDate();
		if (da != db) {
			if (da == 0) {
				return 1;
			}
			if (db == 0) {
				return -1;
			}
			return Long.compare(db, da);
		}
		return String.CASE_INSENSITIVE_ORDER.compare(a._path, b._path);
	};

	private void walk(PathInfo folder, String prefix, Known known, String above, String[] needles,
			Predicate<PathInfo> visible, List<Found> found) {
		for (String name : known._children) {
			PathInfo child = folder.child(name);
			File dir = child.toFile();
			if (Inboxes.isInbox(dir)) {
				// The inbox is never a tile of a listing, and not a folder to find either: it is
				// reached through ?type=auth, see issue #226.
				continue;
			}
			Known description = known(dir);
			if (description == null) {
				continue;
			}
			if (!visible.test(child)) {
				// Nothing of a folder the caller may not see is answered: not the folder, and not
				// what lies below it, whose path would name it.
				continue;
			}
			String path = prefix + name;
			int rank = rank(description, above, needles);
			if (rank > NONE) {
				found.add(new Found(path, description, rank));
			}
			if (description.descends()) {
				walk(child, path + "/", description, above + " " + description._own, needles, visible, found);
			}
		}
	}

	/** How well the given folder matches, see the class comment; {@link #NONE} for no match. */
	static int rank(Known folder, String above, String[] needles) {
		int result = PREFIX;
		for (String needle : needles) {
			int rank = rankOf(folder, above, needle);
			if (rank == NONE) {
				return NONE;
			}
			result = Math.min(result, rank);
		}
		return result;
	}

	private static int rankOf(Known folder, String above, String needle) {
		if (folder._date.startsWith(needle)) {
			return PREFIX;
		}
		for (String word : folder._words) {
			if (word.startsWith(needle)) {
				return PREFIX;
			}
		}
		if (folder._own.contains(needle) || folder._date.contains(needle)) {
			return INSIDE;
		}
		if (above.contains(needle)) {
			return ABOVE;
		}
		return NONE;
	}

	/** The words of the given text, normalised, see {@link #normalize(String)}. */
	static String[] needles(String text) {
		if (text == null) {
			return NO_NAMES;
		}
		String normal = normalize(text).trim();
		return normal.isEmpty() ? NO_NAMES : BLANKS.split(normal);
	}

	/** The given text in lower case and without accents: <code>Zürich</code> is <code>zurich</code>. */
	static String normalize(String text) {
		return MARKS.matcher(Normalizer.normalize(text, Normalizer.Form.NFD)).replaceAll("")
			.toLowerCase(Locale.ROOT);
	}

	private static String[] words(String text) {
		return Arrays.stream(NON_WORD.split(text)).filter(word -> !word.isEmpty()).toArray(String[]::new);
	}

	/** Whether the tile happened on a day, as the app decides it (<code>folderHasDate</code>). */
	private static boolean hasDate(FolderInfo tile) {
		FolderKind kind = tile.getKind();
		return (kind == FolderKind.ALBUM || kind == FolderKind.COLLECTION || kind == FolderKind.SEARCH)
			&& tile.getEffectiveDate() > 0;
	}

	/** The answered tile: the caller's own copy, never the one kept here. */
	private static FolderInfo copy(FolderInfo tile) {
		return FolderInfo.create().setName(tile.getName()).setTitle(tile.getTitle()).setSubTitle(tile.getSubTitle())
			.setEffectiveDate(tile.getEffectiveDate()).setKind(tile.getKind()).setStarred(tile.isStarred());
	}

	// --- What is known, and how it is kept current, see the class comment. ---

	/**
	 * Starts keeping the finder current from the background of the space whose root is given, see
	 * the class comment: from now on a query reads from memory, and the first walk of the space
	 * starts right away, on a thread of its own.
	 */
	public synchronized void start(File root) {
		if (_background != null) {
			return;
		}
		_root = normal(root);
		String name = root.getName();
		_background = Executors.newSingleThreadExecutor(task -> {
			Thread thread = new Thread(task, "folder-finder " + name);
			thread.setDaemon(true);
			thread.setPriority(Thread.MIN_PRIORITY);
			return thread;
		});
		walkNow();
	}

	/** Stops the background walks, see {@link ImageServlet#destroy()}. */
	public synchronized void close() {
		if (_background != null) {
			_background.shutdownNow();
			_background = null;
		}
	}

	/**
	 * The folder (or the file in it) has changed, and so has the listing above it: both are read
	 * again by the next query, nothing else.
	 */
	@Override
	public void changed(File folder) {
		File changed = normal(folder);
		// Counted before marked, see read(...).
		_changes.incrementAndGet();
		stale(changed);
		stale(changed.getParentFile());
	}

	/**
	 * Like {@link #changed(File)}, for a change that may reach anywhere below the folder (a folder
	 * created, renamed, moved, deleted, photographs filed into folders below): every folder below
	 * it that is known is compared by its modification times here, in the thread of the change, so
	 * that the next query reads again exactly what changed and walks nothing.
	 */
	@Override
	public void changedTree(File folder) {
		File changed = normal(folder);
		changed(changed);
		if (_root == null) {
			// Every query compares the times itself.
			return;
		}
		Disk disk = _disk;
		String below = changed.getPath() + File.separator;
		for (Map.Entry<String, Known> entry : _known.entrySet()) {
			Known known = entry.getValue();
			if (known._stale || !entry.getKey().startsWith(below)) {
				continue;
			}
			if (!known.stampedAs(stamps(disk, new File(entry.getKey())))) {
				known._stale = true;
			}
		}
	}

	private void stale(File folder) {
		if (folder == null) {
			return;
		}
		Known known = _known.get(folder.getPath());
		if (known != null) {
			known._stale = true;
		}
	}

	/**
	 * What is known of the given folder, <code>null</code> where it is no folder (any more): from
	 * memory once the background keeps it current, read where it was never read or was told to have
	 * changed; compared by its modification times before that.
	 */
	private Known known(File dir) {
		if (_root == null) {
			return validated(normal(dir));
		}
		File folder = normal(dir);
		String key = folder.getPath();
		Known before = _known.get(key);
		if (before != null && !before._stale) {
			return before;
		}
		long changes = _changes.get();
		return read(folder, key, before, changes, stamps(_disk, folder));
	}

	/** What is known of the given folder, read again where its modification times differ. */
	private Known validated(File folder) {
		String key = folder.getPath();
		long changes = _changes.get();
		long[] stamps = stamps(_disk, folder);
		Known before = _known.get(key);
		if (before != null && !before._stale && before.stampedAs(stamps)) {
			return before;
		}
		return read(folder, key, before, changes, stamps);
	}

	/** The modification times of the folder, its <code>index.json</code> and its analysis record. */
	private static long[] stamps(Disk disk, File dir) {
		long folderStamp = disk.modified(dir);
		if (folderStamp == 0L) {
			return new long[] { 0L, 0L, 0L };
		}
		return new long[] { folderStamp, disk.modified(new File(dir, "index.json")),
			disk.modified(AnalysisRecord.fileOf(dir)) };
	}

	/**
	 * Reads the given folder.
	 *
	 * @param changes
	 *        How many changes the finder had been told of before anything of the folder was read: a
	 *        change told while it was read may have come too late for what was read, so the folder
	 *        is read again by the next query.
	 */
	private Known read(File dir, String key, Known before, long changes, long[] stamps) {
		Disk disk = _disk;
		File[] entries = stamps[0] == 0L ? null : disk.list(dir);
		if (entries == null) {
			forget(key);
			return null;
		}
		List<String> children = new ArrayList<>();
		boolean holdsFiles = false;
		for (File entry : entries) {
			if (!PhotoSearch.isLibraryEntry(entry.getName())) {
				continue;
			}
			if (entry.isDirectory()) {
				children.add(entry.getName());
			} else {
				holdsFiles = true;
			}
		}
		children.sort(null);
		FolderInfo tile = disk.tile(dir);
		if (tile.getKind() == FolderKind.ALBUM && !holdsFiles && stamps[1] == 0L && !disk.recorded(dir)) {
			// Not recorded yet and holding no file: a folder of folders, which the tile of a listing
			// only learns from the background's record, see ResourceCache#folderInfo(File).
			tile = FolderInfo.create().setName(tile.getName()).setTitle(tile.getTitle())
				.setSubTitle(tile.getSubTitle()).setEffectiveDate(tile.getEffectiveDate()).setKind(FolderKind.FOLDER);
		}
		Known now = new Known(stamps[0], stamps[1], stamps[2], tile, children.toArray(NO_NAMES));
		if (before != null) {
			// A subfolder that is gone is forgotten with everything below it.
			List<String> kept = Arrays.asList(now._children);
			for (String child : before._children) {
				if (!kept.contains(child)) {
					forget(key + File.separator + child);
				}
			}
		}
		_known.put(key, now);
		if (_changes.get() != changes) {
			now._stale = true;
		}
		return now;
	}

	private void forget(String key) {
		if (_known.remove(key) == null) {
			return;
		}
		String below = key + File.separator;
		_known.keySet().removeIf(other -> other.startsWith(below));
	}

	/** The given file as the finder keys it: absolute, normalised. */
	private static File normal(File file) {
		return file.toPath().toAbsolutePath().normalize().toFile();
	}

	/** Starts a background walk where the last one started a {@link #REFRESH_MILLIS minute} ago. */
	private void refreshLater() {
		if (_root != null && System.currentTimeMillis() - _lastWalk >= _refreshMillis) {
			walkNow();
		}
	}

	/** Starts a background walk unless one is under way. */
	private synchronized void walkNow() {
		if (_background == null || !_walking.compareAndSet(false, true)) {
			return;
		}
		_lastWalk = System.currentTimeMillis();
		try {
			_walk = _background.submit((Runnable) this::walk);
		} catch (RejectedExecutionException ex) {
			_walking.set(false);
		}
	}

	/**
	 * The background walk: every folder a query reaches compared by its modification times and
	 * read again where they differ, a folder that is gone forgotten.
	 */
	private void walk() {
		try {
			File root = _root;
			Deque<File> pending = new ArrayDeque<>();
			pending.add(root);
			while (!pending.isEmpty() && !Thread.currentThread().isInterrupted()) {
				File dir = pending.removeFirst();
				Known known = validated(dir);
				if (known == null) {
					continue;
				}
				if (known._tile.getKind() == FolderKind.ALBUM) {
					// Read here rather than by the first suggestion of a move.
					known.span(_disk, dir);
				}
				if (!known.descends()) {
					continue;
				}
				for (String name : known._children) {
					File child = new File(dir, name);
					if (!Inboxes.isInbox(child)) {
						pending.add(child);
					}
				}
			}
		} catch (RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot look through the folders of '" + _root + "': " + ex.getMessage(), ex);
		} finally {
			_walking.set(false);
		}
	}

	// --- For the tests. ---

	/** Counts or slows the finder's access to the disk. */
	void setDisk(Disk disk) {
		_disk = disk;
	}

	/** Lets queries start background walks at the given distance instead of {@link #REFRESH_MILLIS}. */
	void setRefreshMillis(long millis) {
		_refreshMillis = millis;
	}

	/** Waits for the last background walk started. */
	void awaitWalk() throws Exception {
		Future<?> walk;
		synchronized (this) {
			walk = _walk;
		}
		if (walk != null) {
			walk.get(1, TimeUnit.MINUTES);
		}
	}
}
