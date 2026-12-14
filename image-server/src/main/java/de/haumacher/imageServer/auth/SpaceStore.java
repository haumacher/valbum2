/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.auth;

import de.haumacher.imageServer.content.ContentSearch;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.json.JsonWriter;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import de.haumacher.msgbuf.server.io.WriterAdapter;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.io.Reader;
import java.io.StringWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.DateTimeException;
import java.time.ZoneId;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.logging.Logger;

/**
 * What a folder says about itself as a space, read from <code>.valbum/space.json</code> (issue #82).
 *
 * <p>
 * The presence of this file is what makes a folder below the base folder a space, which is why the
 * file is written by whoever administers the machine — by hand, or with the command
 * <code>--create-space</code> of issue #175, see {@link #create(Path, String, String, String)} — and
 * never by a request, so that no request can bring a space into existence. The one thing a starting
 * server writes into it is the inbox it settled on, once, see {@link #storeInbox(Path, String)};
 * the one request that writes it is the administrator's save of the settings of a space that is
 * there already, see {@link #storeSettings(Path, String, String, String, String, String, String,
 * String)} and issue #297.
 * </p>
 *
 * <p>
 * Every rewrite keeps the keys this build does not know as they are written, so that a file a
 * later build extended survives a save of this one.
 * </p>
 *
 * <p>
 * The file format is persisted data and therefore versioned:
 * </p>
 *
 * <pre>
 * {"version":1,"name":"Alice","anonymous":"public","mapUrl":"https://www.google.com/maps?q={lat},{lon}",
 *  "faces":"on","timeZone":"Europe/Berlin","inbox":"Inbox","content":"on",
 *  "contentThreshold":0.12,"similarThreshold":0.6,"burstThreshold":0.97}
 * </pre>
 *
 * <p>
 * Everything is optional: a file holding nothing but <code>{}</code> is a space with the folder's
 * own name, no anonymous access, the default map (issue #112), no face index (issue #124) and the
 * server's own time zone for the photographs that do not say theirs (issue #183), and its inbox
 * at {@link #DEFAULT_INBOX} (issue #226), and no content search (issue #257). An
 * unknown <code>anonymous</code> value is read as {@link #ANONYMOUS_NONE}, the closed one, and an
 * unknown <code>faces</code> value as {@link #FACES_OFF} — a space is never opened and never made
 * to process biometrics by a typo; so is an unknown <code>content</code> value, as
 * {@link #CONTENT_OFF}: describing every photo costs days of background work.
 * </p>
 *
 * <p>
 * The two cuts of the content search (issue #302), <code>contentThreshold</code> for a search by a
 * text and <code>similarThreshold</code> for "More like this", are numbers between <code>0</code>
 * and <code>1</code>; absent, <code>0</code>, or a value out of that range (logged) means the
 * server's built-in cut. A value that is no number is kept as it is written and read as none.
 * </p>
 *
 * <p>
 * The cut of the bursts (issue #315), <code>burstThreshold</code>, is the cosine at or above which
 * two shots taken one after the other are stacked in their album, between
 * {@link ContentSearch#MIN_BURST_THRESHOLD} and <code>1</code>; absent, <code>0</code> or a value
 * out of that range (logged) means {@link ContentSearch#BURST_THRESHOLD}, and a value that is no
 * number is kept and read as none, as with the two cuts of the content search.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
public class SpaceStore {

	/** The name of the file within {@link UserStore#DIRECTORY_NAME} marking a folder as a space. */
	public static final String FILE_NAME = "space.json";

	/** Nobody sees anything here without signing in. */
	public static final String ANONYMOUS_NONE = "none";

	/** An anonymous caller may look at the public images of this space. */
	public static final String ANONYMOUS_PUBLIC = "public";

	/** Nothing in this space is ever looked at for faces, see issue #124. */
	public static final String FACES_OFF = "off";

	/**
	 * The server detects the faces in the photographs of this space, see issue #124.
	 *
	 * <p>
	 * Opt-in, and off wherever the file does not say this word: processing the biometrics of one's
	 * family is the administrator's decision, never a default somebody is surprised by.
	 * </p>
	 */
	public static final String FACES_ON = "on";

	/** No photo of this space is described for the content search, see issue #257. */
	public static final String CONTENT_OFF = "off";

	/**
	 * Every photo of this space is described in the background for the content search, see issue
	 * #257: by the embedder, which may run on another machine, at a cost of seconds to minutes per
	 * photo. Opt-in like {@link #FACES_ON}.
	 */
	public static final String CONTENT_ON = "on";

	/**
	 * Where a position is shown when the space names no map of its own, see issue #112.
	 *
	 * <p>
	 * A URL template carrying <code>{lat}</code> and <code>{lon}</code>. There is no provider to
	 * choose from, because a provider <em>is</em> a template: OpenStreetMap is
	 * <code>https://www.openstreetmap.org/?mlat={lat}&amp;mlon={lon}#map=15/{lat}/{lon}</code>,
	 * Apple Maps is <code>https://maps.apple.com/?ll={lat},{lon}</code>, and a map of one's own is
	 * whatever it is. The app applies the same default where an older server answers none.
	 * </p>
	 */
	public static final String DEFAULT_MAP_URL = "https://www.google.com/maps?q={lat},{lon}";

	/**
	 * The folder of the space's inbox where the file names none, see issue #226: a folder of this
	 * name at the space root, created by the first upload into it.
	 */
	public static final String DEFAULT_INBOX = "Inbox";

	private static final int VERSION = 1;

	private static final String VERSION__PROP = "version";

	private static final String NAME__PROP = "name";

	private static final String ANONYMOUS__PROP = "anonymous";

	private static final String MAP_URL__PROP = "mapUrl";

	private static final String FACES__PROP = "faces";

	private static final String TIME_ZONE__PROP = "timeZone";

	private static final String INBOX__PROP = "inbox";

	private static final String CONTENT__PROP = "content";

	private static final String CONTENT_THRESHOLD__PROP = "contentThreshold";

	private static final String SIMILAR_THRESHOLD__PROP = "similarThreshold";

	private static final String BURST_THRESHOLD__PROP = "burstThreshold";

	/**
	 * Whether the given value can be a space's cut of its bursts, see issue #315: at least
	 * {@link ContentSearch#MIN_BURST_THRESHOLD}, at most <code>1</code>.
	 */
	public static boolean validBurst(double value) {
		return value >= ContentSearch.MIN_BURST_THRESHOLD && value <= 1;
	}

	/**
	 * The cuts of the content search of a space, see issue #302 and
	 * {@link de.haumacher.imageServer.content.ContentSearch}: each between <code>0</code> and
	 * <code>1</code>, <code>0</code> where the space states none and the server's built-in cut holds.
	 *
	 * @param text
	 *        The score below which a search by a text answers no photograph.
	 * @param similar
	 *        The cosine below which "More like this" answers no photograph.
	 */
	public record Thresholds(double text, double similar) {

		/** No cut of the space's own: the built-in ones hold. */
		public static final Thresholds NONE = new Thresholds(0, 0);

		/**
		 * The given cuts, each one that is no cut of a space (not a number, not above
		 * <code>0</code>, above <code>1</code>) read as none.
		 */
		public static Thresholds of(double text, double similar) {
			return new Thresholds(valid(text) ? text : 0, valid(similar) ? similar : 0);
		}

		/** Whether the given value can be a cut of a space: above <code>0</code>, at most <code>1</code>. */
		public static boolean valid(double value) {
			return value > 0 && value <= 1;
		}
	}

	private static final Logger LOG = Logger.getLogger(SpaceStore.class.getName());

	/**
	 * The zone the given <code>timeZone</code> value names, see issue #183.
	 *
	 * @param id
	 *        An IANA zone id such as <code>Europe/Berlin</code> (anything {@link ZoneId#of(String)}
	 *        reads, so a fixed offset such as <code>+01:00</code> too).
	 * @return <code>null</code> for an empty or unknown value.
	 */
	public static ZoneId zoneOf(String id) {
		if (id == null || id.trim().isEmpty()) {
			return null;
		}
		try {
			return ZoneId.of(id.trim());
		} catch (DateTimeException ex) {
			return null;
		}
	}

	/** The refusal of a <code>timeZone</code> value {@link #zoneOf(String)} does not know. */
	public static String unknownTimeZone(String id) {
		return "'" + id + "' is no time zone: give an IANA zone id such as 'Europe/Berlin' or 'UTC'.";
	}

	/** What a space says about itself. */
	public static final class Config {

		private final String _name;

		private final String _anonymous;

		private final String _mapUrl;

		private final String _faces;

		private final String _timeZone;

		private final ZoneId _zone;

		private final String _inbox;

		private final String _content;

		private final Thresholds _thresholds;

		private final double _burst;

		/** Creates a {@link Config} with the default map, see {@link SpaceStore#DEFAULT_MAP_URL}. */
		public Config(String name, String anonymous) {
			this(name, anonymous, "");
		}

		/**
		 * Creates a {@link Config} without a face index, see {@link SpaceStore#FACES_OFF}.
		 *
		 * @param mapUrl
		 *        The map template of this space; the empty string for {@link #DEFAULT_MAP_URL}.
		 */
		public Config(String name, String anonymous, String mapUrl) {
			this(name, anonymous, mapUrl, FACES_OFF);
		}

		/**
		 * Creates a {@link Config}.
		 *
		 * @param faces
		 *        {@link SpaceStore#FACES_ON} or {@link SpaceStore#FACES_OFF}; anything else is off.
		 */
		public Config(String name, String anonymous, String mapUrl, String faces) {
			this(name, anonymous, mapUrl, faces, "");
		}

		/**
		 * Creates a {@link Config}.
		 *
		 * @param timeZone
		 *        The zone a photograph that does not say its own is dated in, see issue #183; the
		 *        empty string (or an unknown id) for the server's own zone.
		 */
		public Config(String name, String anonymous, String mapUrl, String faces, String timeZone) {
			this(name, anonymous, mapUrl, faces, timeZone, "");
		}

		/**
		 * Creates a {@link Config}.
		 *
		 * @param inbox
		 *        The path of the space's inbox relative to its root as the file names it, see issue
		 *        #226; the empty string where it names none (the inbox is then
		 *        {@link SpaceStore#DEFAULT_INBOX}). A path {@link SpaceStore#checkInbox(String)}
		 *        refuses is logged and read as none.
		 */
		public Config(String name, String anonymous, String mapUrl, String faces, String timeZone, String inbox) {
			this(name, anonymous, mapUrl, faces, timeZone, inbox, CONTENT_OFF);
		}

		/**
		 * Creates a {@link Config}.
		 *
		 * @param content
		 *        {@link SpaceStore#CONTENT_ON} or {@link SpaceStore#CONTENT_OFF}; anything else is off,
		 *        see issue #257.
		 */
		public Config(String name, String anonymous, String mapUrl, String faces, String timeZone, String inbox,
				String content) {
			this(name, anonymous, mapUrl, faces, timeZone, inbox, content, Thresholds.NONE);
		}

		/**
		 * Creates a {@link Config}.
		 *
		 * @param thresholds
		 *        The cuts of the content search, see issue #302; a cut that is none of a space is
		 *        read as none, see {@link Thresholds#of(double, double)}.
		 */
		public Config(String name, String anonymous, String mapUrl, String faces, String timeZone, String inbox,
				String content, Thresholds thresholds) {
			this(name, anonymous, mapUrl, faces, timeZone, inbox, content, thresholds, 0);
		}

		/**
		 * Creates a {@link Config}.
		 *
		 * @param burst
		 *        The cut of the bursts, see issue #315 and {@link #getBurstThreshold()}; one that is
		 *        none of a space (see {@link SpaceStore#validBurst(double)}) is read as none.
		 */
		public Config(String name, String anonymous, String mapUrl, String faces, String timeZone, String inbox,
				String content, Thresholds thresholds, double burst) {
			_burst = validBurst(burst) ? burst : 0;
			_thresholds = thresholds == null ? Thresholds.NONE : Thresholds.of(thresholds.text(), thresholds.similar());
			_content = CONTENT_ON.equals(content) ? CONTENT_ON : CONTENT_OFF;
			_name = name;
			_anonymous = anonymous;
			_mapUrl = mapUrl == null || mapUrl.trim().isEmpty() ? DEFAULT_MAP_URL : mapUrl.trim();
			_faces = FACES_ON.equals(faces) ? FACES_ON : FACES_OFF;
			_timeZone = timeZone == null ? "" : timeZone.trim();
			ZoneId zone = zoneOf(_timeZone);
			if (zone == null && !_timeZone.isEmpty()) {
				LOG.warning("The space '" + name + "' names the time zone '" + _timeZone
					+ "', which this server does not know; its photographs are dated in the server's zone "
					+ ZoneId.systemDefault() + ".");
			}
			_zone = zone;
			String stored = inbox == null ? "" : inbox.trim();
			String problem = stored.isEmpty() ? null : checkInbox(stored);
			if (problem != null) {
				LOG.warning("The space '" + name + "' names the inbox '" + stored + "': " + problem
					+ " Its inbox is '" + DEFAULT_INBOX + "'.");
				stored = "";
			}
			_inbox = stored;
		}

		/**
		 * The path of the space's inbox relative to its root, see issue #226: what the file names,
		 * else {@link SpaceStore#DEFAULT_INBOX}. Never empty.
		 */
		public String getInbox() {
			return _inbox.isEmpty() ? DEFAULT_INBOX : _inbox;
		}

		/** This configuration with the given inbox, see {@link #getInbox()}. */
		public Config withInbox(String inbox) {
			return new Config(_name, _anonymous, _mapUrl, _faces, _timeZone, inbox, _content, _thresholds, _burst);
		}

		/** This configuration with the given content search, see {@link #isContentEnabled()}. */
		public Config withContent(String content) {
			return new Config(_name, _anonymous, _mapUrl, _faces, _timeZone, _inbox, content, _thresholds, _burst);
		}

		/** This configuration with the given cuts of the content search, see {@link #getThresholds()}. */
		public Config withThresholds(Thresholds thresholds) {
			return new Config(_name, _anonymous, _mapUrl, _faces, _timeZone, _inbox, _content, thresholds, _burst);
		}

		/** This configuration with the given cut of the bursts, see {@link #getBurstThreshold()}. */
		public Config withBurstThreshold(double burst) {
			return new Config(_name, _anonymous, _mapUrl, _faces, _timeZone, _inbox, _content, _thresholds, burst);
		}

		/**
		 * The cut of the bursts the space states, see issue #315: the cosine at or above which two
		 * shots taken one after the other are one stack; <code>0</code> where it states none, and
		 * {@link ContentSearch#BURST_THRESHOLD} holds.
		 */
		public double getBurstThreshold() {
			return _burst;
		}

		/**
		 * The cuts of the content search the space states, see issue #302: each <code>0</code> where
		 * it states none, and the server's built-in cut holds.
		 */
		public Thresholds getThresholds() {
			return _thresholds;
		}

		/**
		 * Whether the file names the inbox itself, see issue #226; a space that does not has not
		 * been settled by {@link de.haumacher.imageServer.InboxMigration} yet.
		 */
		public boolean hasStoredInbox() {
			return !_inbox.isEmpty();
		}

		/**
		 * The <code>timeZone</code> the file says, as written; empty where it says none (issue #183).
		 */
		public String getTimeZone() {
			return _timeZone;
		}

		/**
		 * The zone the wall clock of a photograph is read in where the file carries neither an
		 * offset nor a GPS time, and a date in a file name is read in (issue #183).
		 *
		 * <p>
		 * The space's {@link #getTimeZone() timeZone}, else &mdash; missing or unknown &mdash; the
		 * server's own zone, asked at every call so that a test may set it.
		 * </p>
		 */
		public ZoneId getZone() {
			return _zone == null ? ZoneId.systemDefault() : _zone;
		}

		/** {@link SpaceStore#FACES_OFF} or {@link SpaceStore#FACES_ON}, see issue #124. */
		public String getFaces() {
			return _faces;
		}

		/**
		 * Whether the server looks for faces in the photographs of this space, see issue #124.
		 *
		 * <p>
		 * <code>false</code> unless the file says <code>"faces":"on"</code>: an unknown value, a
		 * missing one and a file that is not there at all all mean no.
		 * </p>
		 */
		public boolean isFacesEnabled() {
			return FACES_ON.equals(_faces);
		}

		/** {@link SpaceStore#CONTENT_OFF} or {@link SpaceStore#CONTENT_ON}, see issue #257. */
		public String getContent() {
			return _content;
		}

		/**
		 * Whether the server describes the photographs of this space for the content search, see
		 * issue #257.
		 *
		 * <p>
		 * <code>false</code> unless the file says <code>"content":"on"</code>, like
		 * {@link #isFacesEnabled()}.
		 * </p>
		 */
		public boolean isContentEnabled() {
			return CONTENT_ON.equals(_content);
		}

		/** The name to show for this space; the folder name when the file gives none. */
		public String getName() {
			return _name;
		}

		/** {@link SpaceStore#ANONYMOUS_NONE} or {@link SpaceStore#ANONYMOUS_PUBLIC}. */
		public String getAnonymous() {
			return _anonymous;
		}

		/**
		 * The URL template a position of this space is shown on a map with, see issue #112.
		 *
		 * <p>
		 * Never empty: a space that names none is answered {@link SpaceStore#DEFAULT_MAP_URL}, so
		 * that every space has a map and the app never has to decide what "nothing" means.
		 * </p>
		 */
		public String getMapUrl() {
			return _mapUrl;
		}

		/** Whether an anonymous caller may look at the public images of this space. */
		public boolean isAnonymousAllowed() {
			return ANONYMOUS_PUBLIC.equals(_anonymous);
		}

		@Override
		public String toString() {
			return "Space[" + _name + ", anonymous=" + _anonymous + ", map=" + _mapUrl + ", faces="
				+ _faces + ", timeZone=" + _timeZone + ", inbox=" + getInbox() + ", content=" + _content
				+ ", thresholds=" + _thresholds.text() + "/" + _thresholds.similar() + ", burst=" + _burst + "]";
		}
	}

	/** The file marking the given folder as a space, whether it exists or not. */
	public static Path file(Path spaceRoot) {
		return spaceRoot.resolve(UserStore.DIRECTORY_NAME).resolve(FILE_NAME);
	}

	/** Whether the given folder carries a {@value #FILE_NAME} and is therefore a space. */
	public static boolean isSpace(Path folder) {
		return Files.isRegularFile(file(folder));
	}

	/**
	 * Reads the configuration of the space at the given folder.
	 *
	 * @param folderName
	 *        The name the space is addressed by, used when the file names none.
	 * @throws IOException
	 *         If the file is there but cannot be read; a space whose configuration is broken is
	 *         not silently served with defaults.
	 */
	public static Config load(Path spaceRoot, String folderName) throws IOException {
		Path file = file(spaceRoot);
		if (!Files.isRegularFile(file)) {
			return new Config(folderName, ANONYMOUS_NONE);
		}
		Stored stored = readStored(file);
		return new Config(stored.name.trim().isEmpty() ? folderName : stored.name.trim(),
			ANONYMOUS_PUBLIC.equals(stored.anonymous) ? ANONYMOUS_PUBLIC : ANONYMOUS_NONE, stored.mapUrl,
			stored.faces.trim(), stored.timeZone, stored.inbox, stored.content.trim(),
			thresholds(stored, folderName), burst(stored, folderName));
	}

	/** The cut of the bursts the given file states, one that is none of a space logged and read as none. */
	private static double burst(Stored stored, String folderName) {
		double value = stored.burstThreshold == null ? 0 : stored.burstThreshold.doubleValue();
		if (value != 0 && !validBurst(value)) {
			LOG.warning("The space '" + folderName + "' names the cut " + value + " of its bursts, which lies outside "
				+ ContentSearch.MIN_BURST_THRESHOLD + " to 1; the built-in cut holds.");
			return 0;
		}
		return value;
	}

	/** The cuts the given file states, each one that is none of a space logged and read as none. */
	private static Thresholds thresholds(Stored stored, String folderName) {
		double text = stored.contentThreshold == null ? 0 : stored.contentThreshold.doubleValue();
		double similar = stored.similarThreshold == null ? 0 : stored.similarThreshold.doubleValue();
		for (double value : new double[] { text, similar }) {
			if (value != 0 && !Thresholds.valid(value)) {
				LOG.warning("The space '" + folderName + "' names the cut " + value
					+ " of its content search, which lies outside 0 to 1; the built-in cut holds.");
			}
		}
		return Thresholds.of(text, similar);
	}

	/** The values of a {@value #FILE_NAME} exactly as they are written, empty where one is absent. */
	private static final class Stored {
		String name = "";

		String anonymous = "";

		String mapUrl = "";

		String faces = "";

		String timeZone = "";

		String inbox = "";

		String content = "";

		/** The <code>contentThreshold</code> as it is written, <code>null</code> where it is absent. */
		Double contentThreshold;

		/** The <code>similarThreshold</code> as it is written, <code>null</code> where it is absent. */
		Double similarThreshold;

		/** The <code>burstThreshold</code> as it is written, <code>null</code> where it is absent. */
		Double burstThreshold;

		/**
		 * The keys this build does not know, with their values as JSON, in the order they are
		 * written: kept on every rewrite, so that a file a later build wrote survives a save of this
		 * one, see issue #297.
		 */
		final Map<String, String> unknown = new LinkedHashMap<>();
	}

	/**
	 * Reads the given file as it is written.
	 *
	 * @throws IOException
	 *         If it cannot be read; a broken file is never answered with defaults.
	 */
	private static Stored readStored(Path file) throws IOException {
		Stored result = new Stored();
		try (Reader reader = new InputStreamReader(Files.newInputStream(file), StandardCharsets.UTF_8);
				JsonReader in = new JsonReader(new ReaderAdapter(reader))) {
			in.beginObject();
			while (in.hasNext()) {
				String key = in.nextName();
				switch (key) {
					case NAME__PROP:
						result.name = in.nextString();
						break;
					case ANONYMOUS__PROP:
						result.anonymous = in.nextString();
						break;
					case MAP_URL__PROP:
						result.mapUrl = in.nextString();
						break;
					case FACES__PROP:
						result.faces = in.nextString();
						break;
					case TIME_ZONE__PROP:
						result.timeZone = in.nextString();
						break;
					case INBOX__PROP:
						result.inbox = in.nextString();
						break;
					case CONTENT__PROP:
						result.content = in.nextString();
						break;
					case CONTENT_THRESHOLD__PROP:
					case SIMILAR_THRESHOLD__PROP:
					case BURST_THRESHOLD__PROP:
						if (in.peek() == de.haumacher.msgbuf.json.JsonToken.NUMBER) {
							double value = in.nextDouble();
							if (CONTENT_THRESHOLD__PROP.equals(key)) {
								result.contentThreshold = Double.valueOf(value);
							} else if (SIMILAR_THRESHOLD__PROP.equals(key)) {
								result.similarThreshold = Double.valueOf(value);
							} else {
								result.burstThreshold = Double.valueOf(value);
							}
						} else {
							// No number: kept as it is written, and read as none.
							LOG.warning("'" + file + "' names no number as its '" + key + "'; the built-in cut holds.");
							result.unknown.put(key, rawValue(in));
						}
						break;
					case VERSION__PROP:
						// Written anew with every write.
						in.skipValue();
						break;
					default:
						result.unknown.put(key, rawValue(in));
						break;
				}
			}
			in.endObject();
		} catch (RuntimeException ex) {
			throw new IOException("Cannot read '" + file + "': " + ex.getMessage(), ex);
		}
		return result;
	}

	/** The next value of the given reader as JSON text, exactly as far as JSON can tell. */
	private static String rawValue(JsonReader in) throws IOException {
		StringWriter buffer = new StringWriter();
		try (JsonWriter out = new JsonWriter(new WriterAdapter(buffer))) {
			// A single scalar is no JSON document, but it is a JSON value.
			out.setLenient(true);
			copyValue(in, out);
		}
		return buffer.toString();
	}

	/** Copies the next value of the given reader to the given writer. */
	private static void copyValue(JsonReader in, JsonWriter out) throws IOException {
		switch (in.peek()) {
			case BEGIN_OBJECT:
				in.beginObject();
				out.beginObject();
				while (in.hasNext()) {
					out.name(in.nextName());
					copyValue(in, out);
				}
				in.endObject();
				out.endObject();
				break;
			case BEGIN_ARRAY:
				in.beginArray();
				out.beginArray();
				while (in.hasNext()) {
					copyValue(in, out);
				}
				in.endArray();
				out.endArray();
				break;
			case STRING:
				out.value(in.nextString());
				break;
			case NUMBER:
				// The literal as written: no number is rounded on its way through.
				out.jsonValue(in.nextString());
				break;
			case BOOLEAN:
				out.value(in.nextBoolean());
				break;
			case NULL:
				in.nextNull();
				out.nullValue();
				break;
			default:
				throw new IOException("Unexpected " + in.peek() + " at " + in.getPath() + ".");
		}
	}

	/**
	 * Why the given value cannot name the inbox of a space, <code>null</code> where it can, see
	 * issue #226.
	 *
	 * <p>
	 * A path relative to the space root, its segments separated by <code>/</code>: every segment a
	 * legal folder name that the library does not ignore (no leading dot, no <code>..</code>, no
	 * litter of issue #173), so that the inbox is an ordinary folder of the library and never a
	 * place below <code>.valbum</code> or outside the space.
	 * </p>
	 */
	public static String checkInbox(String inbox) {
		if (inbox == null || inbox.trim().isEmpty()) {
			return "An inbox needs a folder name.";
		}
		for (String segment : inbox.trim().split("/", -1)) {
			if (segment.isEmpty() || !segment.equals(segment.trim())
				|| !de.haumacher.imageServer.FolderNames.isLegal(segment)
				|| de.haumacher.imageServer.LibraryFiles.isIgnored(segment)) {
				return "'" + inbox + "' is no folder of the space: name a folder below the space root, "
					+ "its segments separated by '/', none of them empty or starting with a dot.";
			}
		}
		return null;
	}

	/**
	 * Writes the inbox of the space at the given folder into its {@value #FILE_NAME}, see issue
	 * #226, keeping everything else the file says exactly as it is written; a file that is not
	 * there yet is written with the defaults {@link #load(Path, String)} reads anyway.
	 *
	 * <p>
	 * The one write of the running server into this file: the decision of
	 * {@link de.haumacher.imageServer.InboxMigration}, made once and written down so that it is
	 * not made again, differently, at the next start.
	 * </p>
	 *
	 * @throws IOException
	 *         If the file is there but cannot be read; it is not touched then.
	 * @throws IllegalArgumentException
	 *         If {@link #checkInbox(String)} refuses the path; nothing is written then.
	 */
	public static void storeInbox(Path spaceRoot, String inbox) throws IOException {
		String problem = checkInbox(inbox);
		if (problem != null) {
			throw new IllegalArgumentException(problem);
		}
		Path file = file(spaceRoot);
		Stored stored = Files.isRegularFile(file) ? readStored(file) : new Stored();
		stored.inbox = inbox.trim();
		write(spaceRoot, stored, true);
	}

	/**
	 * Writes the configuration of the space at the given folder, creating the folder's
	 * {@value UserStore#DIRECTORY_NAME} if it has none.
	 *
	 * <p>
	 * Used by the migration of issue #82, which turns the folders of a per-user library into
	 * spaces; the running server never writes this file.
	 * </p>
	 */
	public static void store(Path spaceRoot, Config config) throws IOException {
		Thresholds thresholds = config.getThresholds();
		write(spaceRoot, config.getName(), config.getAnonymous(), config.getMapUrl(), config.getFaces(),
			config.getTimeZone().isEmpty() ? null : config.getTimeZone(),
			config.hasStoredInbox() ? config.getInbox() : null, config.isContentEnabled() ? CONTENT_ON : null,
			thresholds.text() == 0 ? null : Double.valueOf(thresholds.text()),
			thresholds.similar() == 0 ? null : Double.valueOf(thresholds.similar()),
			config.getBurstThreshold() == 0 ? null : Double.valueOf(config.getBurstThreshold()), Collections.emptyMap(),
			true);
	}

	/**
	 * Makes the given folder a space, see issue #175: writes a new {@value #FILE_NAME}, creating the
	 * folder and its {@value UserStore#DIRECTORY_NAME} where they are missing.
	 *
	 * <p>
	 * What is written is exactly what {@link #load(Path, String)} reads back: the name only where
	 * one is given (else the folder's own name is the space's, and follows a renamed folder), the
	 * anonymous access and the face index as the two words this class knows, and no map template,
	 * so that the space shows positions on {@link #DEFAULT_MAP_URL} until somebody names another.
	 * </p>
	 *
	 * @param name
	 *        The name to show for the space; empty for the folder's own name.
	 * @param anonymous
	 *        {@link #ANONYMOUS_NONE} or {@link #ANONYMOUS_PUBLIC}.
	 * @param faces
	 *        {@link #FACES_OFF} or {@link #FACES_ON}.
	 * @throws java.nio.file.FileAlreadyExistsException
	 *         If the folder is a space already; its file is not touched then.
	 * @throws IllegalArgumentException
	 *         If <code>anonymous</code> or <code>faces</code> is not one of the words this class
	 *         reads.
	 */
	public static void create(Path spaceRoot, String name, String anonymous, String faces) throws IOException {
		create(spaceRoot, name, anonymous, faces, null);
	}

	/**
	 * Makes the given folder a space, see {@link #create(Path, String, String, String)}, naming the
	 * zone its photographs are dated in where they do not say theirs (issue #183).
	 *
	 * @param timeZone
	 *        An id {@link #zoneOf(String)} knows; <code>null</code> or empty to leave it out, so that
	 *        the space follows the server's zone.
	 * @throws IllegalArgumentException
	 *         If <code>timeZone</code> names no zone; nothing is written then.
	 */
	public static void create(Path spaceRoot, String name, String anonymous, String faces, String timeZone)
			throws IOException {
		String zone = timeZone == null ? "" : timeZone.trim();
		if (!zone.isEmpty() && zoneOf(zone) == null) {
			throw new IllegalArgumentException(unknownTimeZone(timeZone));
		}
		if (!ANONYMOUS_NONE.equals(anonymous) && !ANONYMOUS_PUBLIC.equals(anonymous)) {
			throw new IllegalArgumentException("Anonymous access is '" + ANONYMOUS_NONE + "' or '"
				+ ANONYMOUS_PUBLIC + "', not '" + anonymous + "'.");
		}
		if (!FACES_OFF.equals(faces) && !FACES_ON.equals(faces)) {
			throw new IllegalArgumentException("The face index is '" + FACES_ON + "' or '" + FACES_OFF
				+ "', not '" + faces + "'.");
		}
		String trimmed = name == null ? "" : name.trim();
		write(spaceRoot, trimmed.isEmpty() ? null : trimmed, anonymous, null, faces, zone.isEmpty() ? null : zone,
			null, null, null, null, null, Collections.emptyMap(), false);
	}

	/**
	 * Writes what the administrator of the space at the given folder set in the app, see issue
	 * #297, keeping every key the file says that is not set here exactly as it is written, the
	 * ones this build does not know included.
	 *
	 * <p>
	 * Each value is written as {@link #load(Path, String)} reads it back, and left out where the
	 * file did not say it and the value is what its absence means anyway: a name that is the
	 * folder's own, the {@link #DEFAULT_MAP_URL default map}, the server's zone, the
	 * {@link #DEFAULT_INBOX default inbox}. So a space that never named its map keeps following
	 * the default, and one that follows its folder's name keeps following it.
	 * </p>
	 *
	 * <p>
	 * The values are not checked here: that is the business of the caller, who answers a refusal
	 * with its reason, see {@link de.haumacher.imageServer.SpaceConfiguration}.
	 * </p>
	 *
	 * @param folderName
	 *        The name the space is addressed by, which a name equal to it need not repeat.
	 * @param name
	 *        The name to store; <code>null</code> or empty to keep the file's: the app of issue
	 *        #345 sends none.
	 * @param faces
	 *        {@link #FACES_ON} or {@link #FACES_OFF}.
	 * @param mapUrl
	 *        The map template; empty for the default.
	 * @param timeZone
	 *        The zone id; empty for the server's.
	 * @throws IOException
	 *         If the file is there but cannot be read; it is not touched then.
	 */
	public static void storeSettings(Path spaceRoot, String folderName, String name, String anonymous, String faces,
			String mapUrl, String timeZone, String inbox) throws IOException {
		storeSettings(spaceRoot, folderName, name, anonymous, faces, mapUrl, timeZone, inbox, null);
	}

	/**
	 * Writes what the administrator of the space at the given folder set in the app, see
	 * {@link #storeSettings(Path, String, String, String, String, String, String, String)}, with the
	 * content search of issue #257.
	 *
	 * @param content
	 *        {@link #CONTENT_ON} or {@link #CONTENT_OFF}; <code>null</code> to keep what the file
	 *        says (an app that does not know the switch).
	 */
	public static void storeSettings(Path spaceRoot, String folderName, String name, String anonymous, String faces,
			String mapUrl, String timeZone, String inbox, String content) throws IOException {
		storeSettings(spaceRoot, folderName, name, anonymous, faces, mapUrl, timeZone, inbox, content, null);
	}

	/**
	 * Writes what the administrator of the space at the given folder set in the app, see
	 * {@link #storeSettings(Path, String, String, String, String, String, String, String, String)},
	 * with the cuts of the content search of issue #302.
	 *
	 * @param thresholds
	 *        The cuts, each between <code>0</code> and <code>1</code>, <code>0</code> to take the
	 *        space's own cut away (the built-in one holds then); <code>null</code> to keep what the
	 *        file says (an app that does not know them).
	 */
	public static void storeSettings(Path spaceRoot, String folderName, String name, String anonymous, String faces,
			String mapUrl, String timeZone, String inbox, String content, Thresholds thresholds) throws IOException {
		storeSettings(spaceRoot, folderName, name, anonymous, faces, mapUrl, timeZone, inbox, content, thresholds, null);
	}

	/**
	 * Writes what the administrator of the space at the given folder set in the app, see
	 * {@link #storeSettings(Path, String, String, String, String, String, String, String, String, Thresholds)},
	 * with the cut of the bursts of issue #315.
	 *
	 * @param burst
	 *        The cut, between {@link ContentSearch#MIN_BURST_THRESHOLD} and <code>1</code>,
	 *        <code>0</code> to take the space's own cut away; <code>null</code> to keep what the
	 *        file says (an app that does not know it).
	 */
	public static void storeSettings(Path spaceRoot, String folderName, String name, String anonymous, String faces,
			String mapUrl, String timeZone, String inbox, String content, Thresholds thresholds, Double burst)
			throws IOException {
		Path file = file(spaceRoot);
		Stored stored = Files.isRegularFile(file) ? readStored(file) : new Stored();
		String newName = trim(name);
		if (!newName.isEmpty()) {
			stored.name = stored.name.trim().isEmpty() && newName.equals(folderName) ? "" : newName;
		}
		stored.anonymous = ANONYMOUS_PUBLIC.equals(anonymous) ? ANONYMOUS_PUBLIC : ANONYMOUS_NONE;
		stored.faces = FACES_ON.equals(faces) ? FACES_ON : FACES_OFF;
		String newMap = trim(mapUrl);
		stored.mapUrl = stored.mapUrl.trim().isEmpty() && newMap.equals(DEFAULT_MAP_URL) ? "" : newMap;
		stored.timeZone = trim(timeZone);
		String newInbox = trim(inbox);
		stored.inbox = stored.inbox.trim().isEmpty() && newInbox.equals(DEFAULT_INBOX) ? "" : newInbox;
		if (content != null) {
			// Off where the file never said it stays unsaid: its absence means off anyway.
			stored.content = CONTENT_ON.equals(content) ? CONTENT_ON
				: stored.content.trim().isEmpty() ? "" : CONTENT_OFF;
		}
		if (thresholds != null) {
			// None is unsaid: its absence means the built-in cut anyway.
			stored.contentThreshold = thresholds.text() == 0 ? null : Double.valueOf(thresholds.text());
			stored.similarThreshold = thresholds.similar() == 0 ? null : Double.valueOf(thresholds.similar());
			// What was kept because it was no number is replaced by what is set now.
			stored.unknown.remove(CONTENT_THRESHOLD__PROP);
			stored.unknown.remove(SIMILAR_THRESHOLD__PROP);
		}
		if (burst != null) {
			stored.burstThreshold = burst.doubleValue() == 0 ? null : burst;
			stored.unknown.remove(BURST_THRESHOLD__PROP);
		}
		write(spaceRoot, stored, true);
	}

	private static String trim(String value) {
		return value == null ? "" : value.trim();
	}

	/**
	 * Writes the given name as the name of the space at the given folder, everything else the file
	 * says kept as it is written: the title somebody gave the space's top-level folder, see issue
	 * #345.
	 *
	 * <p>
	 * Written as a save of the settings writes it, through a temporary sibling, and where there is
	 * no file yet, one is written, as a save of the settings writes one.
	 * </p>
	 *
	 * @param name
	 *        The name; <code>null</code> or empty writes nothing.
	 * @throws IOException
	 *         If the file is there but cannot be read; it is not touched then.
	 */
	public static void storeName(Path spaceRoot, String name) throws IOException {
		String newName = trim(name);
		if (newName.isEmpty()) {
			return;
		}
		Path file = file(spaceRoot);
		Stored stored = Files.isRegularFile(file) ? readStored(file) : new Stored();
		if (newName.equals(stored.name.trim())) {
			return;
		}
		stored.name = newName;
		write(spaceRoot, stored, true);
	}

	/**
	 * Rewrites the {@value #FILE_NAME} of a library moved into a space, see
	 * <code>--move-into-space</code>, writing it where there is none.
	 *
	 * <p>
	 * What the file said is kept as it was written - a name only where it gave one, a map template
	 * only where it named one, the face index, the time zone of issue #183 and the inbox of issue
	 * #226 only where it named them - and only the given values replace it.
	 * </p>
	 *
	 * @param name
	 *        The name to show for the space; <code>null</code> or empty to keep the file's.
	 * @param anonymous
	 *        {@link #ANONYMOUS_NONE} or {@link #ANONYMOUS_PUBLIC}.
	 * @throws IOException
	 *         If the file is there but cannot be read; it is not touched then.
	 */
	public static void rewrite(Path spaceRoot, String name, String anonymous) throws IOException {
		Path file = file(spaceRoot);
		Stored stored = Files.isRegularFile(file) ? readStored(file) : new Stored();
		String given = name == null ? "" : name.trim();
		stored.name = given.isEmpty() ? stored.name.trim() : given;
		stored.anonymous = ANONYMOUS_PUBLIC.equals(anonymous) ? ANONYMOUS_PUBLIC : ANONYMOUS_NONE;
		write(spaceRoot, stored, true);
	}

	/** Writes what was read, see {@link #readStored(Path)}, leaving out what it does not say. */
	private static void write(Path spaceRoot, Stored stored, boolean replace) throws IOException {
		write(spaceRoot, stored.name.trim().isEmpty() ? null : stored.name.trim(),
			ANONYMOUS_PUBLIC.equals(stored.anonymous) ? ANONYMOUS_PUBLIC : ANONYMOUS_NONE,
			stored.mapUrl.trim().isEmpty() ? null : stored.mapUrl.trim(),
			FACES_ON.equals(stored.faces.trim()) ? FACES_ON : FACES_OFF,
			stored.timeZone.trim().isEmpty() ? null : stored.timeZone.trim(),
			stored.inbox.trim().isEmpty() ? null : stored.inbox.trim(),
			stored.content.trim().isEmpty() ? null
				: CONTENT_ON.equals(stored.content.trim()) ? CONTENT_ON : CONTENT_OFF,
			stored.contentThreshold, stored.similarThreshold, stored.burstThreshold, stored.unknown, replace);
	}

	/**
	 * Writes the file through a temporary sibling, so that a space is never half-written.
	 *
	 * @param name
	 *        <code>null</code> to leave the name out.
	 * @param mapUrl
	 *        <code>null</code> to leave the map template out.
	 * @param timeZone
	 *        <code>null</code> to leave the time zone out.
	 * @param inbox
	 *        <code>null</code> to leave the inbox out, see issue #226.
	 * @param content
	 *        <code>null</code> to leave the content search out, see issue #257.
	 * @param contentThreshold
	 *        <code>null</code> to leave the cut of a search by a text out, see issue #302.
	 * @param similarThreshold
	 *        <code>null</code> to leave the cut of "More like this" out.
	 * @param burstThreshold
	 *        <code>null</code> to leave the cut of the bursts out, see issue #315.
	 * @param unknown
	 *        The keys this build does not know, with their values as JSON, written behind the
	 *        ones it knows, see issue #297.
	 * @param replace
	 *        Whether an existing file is replaced; otherwise it is left as it is and the call fails.
	 */
	private static void write(Path spaceRoot, String name, String anonymous, String mapUrl, String faces,
			String timeZone, String inbox, String content, Double contentThreshold, Double similarThreshold,
			Double burstThreshold, Map<String, String> unknown, boolean replace) throws IOException {
		Path file = file(spaceRoot);
		Files.createDirectories(file.getParent());
		Path tmp = file.resolveSibling(FILE_NAME + ".tmp");
		try {
			try (Writer writer = new OutputStreamWriter(Files.newOutputStream(tmp), StandardCharsets.UTF_8);
					JsonWriter out = new JsonWriter(new WriterAdapter(writer))) {
				out.beginObject();
				out.name(VERSION__PROP);
				out.value(VERSION);
				if (name != null) {
					out.name(NAME__PROP);
					out.value(name);
				}
				out.name(ANONYMOUS__PROP);
				out.value(anonymous);
				if (mapUrl != null) {
					out.name(MAP_URL__PROP);
					out.value(mapUrl);
				}
				out.name(FACES__PROP);
				out.value(faces);
				if (timeZone != null) {
					out.name(TIME_ZONE__PROP);
					out.value(timeZone);
				}
				if (inbox != null) {
					out.name(INBOX__PROP);
					out.value(inbox);
				}
				if (content != null) {
					out.name(CONTENT__PROP);
					out.value(content);
				}
				if (contentThreshold != null) {
					out.name(CONTENT_THRESHOLD__PROP);
					out.value(contentThreshold.doubleValue());
				}
				if (similarThreshold != null) {
					out.name(SIMILAR_THRESHOLD__PROP);
					out.value(similarThreshold.doubleValue());
				}
				if (burstThreshold != null) {
					out.name(BURST_THRESHOLD__PROP);
					out.value(burstThreshold.doubleValue());
				}
				for (Map.Entry<String, String> entry : unknown.entrySet()) {
					out.name(entry.getKey());
					out.jsonValue(entry.getValue());
				}
				out.endObject();
			}
			if (replace) {
				Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING);
			} else {
				// No REPLACE_EXISTING: a space that appeared in the meantime is never overwritten.
				Files.move(tmp, file);
			}
		} finally {
			Files.deleteIfExists(tmp);
		}
	}
}
