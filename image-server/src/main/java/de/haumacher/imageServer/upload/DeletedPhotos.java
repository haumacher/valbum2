/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.upload;

import de.haumacher.imageServer.PreviewCache;
import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.json.JsonWriter;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import de.haumacher.msgbuf.server.io.WriterAdapter;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * The contents somebody deleted from one space, by their hash, see issue #352: what keeps the
 * camera-roll sync from bringing a photograph back that is gone from the library and still on the
 * phone.
 *
 * <p>
 * Kept in <code>.valbum/{@value #FILE_NAME}</code>. Unlike the {@link HashIndex} this is a truth and
 * part of a backup: nothing else says what a purge removed.
 * </p>
 *
 * <pre>
 * {"version":1,"hashes":["&lt;64 hex chars&gt;", ...]}
 * </pre>
 *
 * <p>
 * A hash is never taken out again, and need not be: only contents the library does <em>not</em> hold
 * are looked up here, so a photograph uploaded by hand or put back from the trash is simply present.
 * Deleted once more, it is already known.
 * </p>
 *
 * <p>
 * A space without the file (one of a build before #352) takes over what lies in its trash, from the
 * {@value HashCache#FILE_NAME} files there. What was purged before cannot be known.
 * </p>
 */
public class DeletedPhotos {

	private static final Logger LOG = Logger.getLogger(DeletedPhotos.class.getName());

	/** The name of the file below {@value UserStore#DIRECTORY_NAME}. */
	public static final String FILE_NAME = "deleted.json";

	/** The version this build writes. */
	public static final int VERSION = 1;

	private static final String VERSION__PROP = "version";

	private static final String HASHES__PROP = "hashes";

	private final Path _file;

	private final File _trash;

	/** The hashes, <code>null</code> before the first use. */
	private Set<String> _hashes;

	/** Whether the file is there and cannot be read: it is never written over then. */
	private boolean _damaged;

	/**
	 * Creates the memory of the given space; nothing is read before the first use.
	 *
	 * @param trash
	 *        The folder the space's deleted albums and photographs are set aside in.
	 */
	public DeletedPhotos(Path spaceRoot, File trash) {
		_file = spaceRoot.resolve(UserStore.DIRECTORY_NAME).resolve(FILE_NAME);
		_trash = trash;
	}

	/** The file this is kept in. */
	public Path getFile() {
		return _file;
	}

	/** Whether contents of the given hash were deleted from the space. */
	public synchronized boolean contains(String hash) {
		return hashes().contains(hash);
	}

	/** Remembers the given contents as deleted. */
	public synchronized void add(Collection<String> hashes) {
		if (hashes().addAll(hashes)) {
			store();
		}
	}

	/** Remembers everything the given folder of the trash and the folders below it hold. */
	public void addBelow(File folder) {
		Set<String> hashes = new LinkedHashSet<>();
		collect(folder, hashes);
		add(hashes);
	}

	private Set<String> hashes() {
		if (_hashes == null) {
			_hashes = new LinkedHashSet<>();
			if (Files.exists(_file)) {
				load();
			} else {
				collect(_trash, _hashes);
				if (!_hashes.isEmpty()) {
					store();
				}
			}
		}
		return _hashes;
	}

	/** The recorded hashes of the given folder and those below it; nothing is hashed for this. */
	private static void collect(File folder, Set<String> result) {
		if (new File(folder, HashCache.FILE_NAME).isFile()) {
			result.addAll(new HashCache(folder).storedHashByName().values());
		}
		File[] contents = folder.listFiles();
		if (contents == null) {
			return;
		}
		for (File file : contents) {
			if (file.isDirectory() && !Files.isSymbolicLink(file.toPath())
				&& !PreviewCache.CACHE_DIRECTORY_NAME.equals(file.getName())) {
				collect(file, result);
			}
		}
	}

	private void load() {
		try (JsonReader json =
			new JsonReader(new ReaderAdapter(new InputStreamReader(Files.newInputStream(_file), StandardCharsets.UTF_8)))) {
			json.beginObject();
			while (json.hasNext()) {
				if (HASHES__PROP.equals(json.nextName())) {
					json.beginArray();
					while (json.hasNext()) {
						_hashes.add(json.nextString());
					}
					json.endArray();
				} else {
					json.skipValue();
				}
			}
			json.endObject();
		} catch (IOException | RuntimeException ex) {
			_damaged = true;
			LOG.log(Level.WARNING, "Cannot read the deleted photos of '" + _file + "', nothing is written over them: "
				+ ex.getMessage(), ex);
		}
	}

	/** Writes the file; a failure is logged and never fails the delete it belongs to. */
	private void store() {
		if (_damaged) {
			return;
		}
		try {
			Path directory = _file.getParent();
			Files.createDirectories(directory);
			Path tmp = Files.createTempFile(directory, "deleted", ".json");
			try {
				try (Writer writer = new OutputStreamWriter(Files.newOutputStream(tmp), StandardCharsets.UTF_8);
						JsonWriter json = new JsonWriter(new WriterAdapter(writer))) {
					json.beginObject();
					json.name(VERSION__PROP);
					json.value(VERSION);
					json.name(HASHES__PROP);
					json.beginArray();
					for (String hash : _hashes) {
						json.value(hash);
					}
					json.endArray();
					json.endObject();
				}
				Files.move(tmp, _file, StandardCopyOption.REPLACE_EXISTING);
			} finally {
				Files.deleteIfExists(tmp);
			}
		} catch (IOException ex) {
			LOG.log(Level.WARNING, "Cannot write the deleted photos to '" + _file + "': " + ex.getMessage(), ex);
		}
	}
}
