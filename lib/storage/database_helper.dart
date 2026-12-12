import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

/// Singleton database helper — manages schema creation and migrations.
class DatabaseHelper {
  static const String _dbName = 'bitmsg.db';
  static const int _dbVersion = 4;

  Database? _database;
  final DatabaseFactory? _factory; // Allows injection for testing
  final String? _dbPath; // Allows overriding path (e.g. inMemoryDatabasePath for tests)

  DatabaseHelper({DatabaseFactory? factory, String? dbPath})
      : _factory = factory,
        _dbPath = dbPath;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final factory = _factory ?? databaseFactory;
    final String path;
    if (_dbPath != null) {
      path = _dbPath;
    } else {
      final dbDir = await factory.getDatabasesPath();
      path = p.join(dbDir, _dbName);
    }

    return await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Messages table
    await db.execute('''
      CREATE TABLE messages (
        id TEXT PRIMARY KEY,
        conversationId TEXT NOT NULL,
        senderId TEXT NOT NULL,
        recipientId TEXT,
        body TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        status INTEGER NOT NULL DEFAULT 0,
        direction INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_messages_conversation ON messages (conversationId, timestamp DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_messages_status ON messages (status)',
    );

    // Peers / contacts table
    await db.execute('''
      CREATE TABLE peers (
        deviceId TEXT PRIMARY KEY,
        publicKey TEXT NOT NULL,
        encryptionKey TEXT,
        nickname TEXT,
        lastSeen INTEGER
      )
    ''');

    // Store-and-forward outbox
    await db.execute('''
      CREATE TABLE pending_messages (
        messageId TEXT PRIMARY KEY,
        recipientId TEXT NOT NULL,
        envelopeBytes BLOB NOT NULL,
        createdAt INTEGER NOT NULL,
        retryCount INTEGER NOT NULL DEFAULT 0,
        lastAttemptAt INTEGER,
        expiresAt INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_pending_recipient ON pending_messages (recipientId)',
    );
    await db.execute(
      'CREATE INDEX idx_pending_expires ON pending_messages (expiresAt)',
    );

    await _createPackageTables(db);
  }

  Future<void> _createPackageTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS relief_packages (
        trackingId TEXT PRIMARY KEY,
        qrToken TEXT NOT NULL UNIQUE,
        itemName TEXT NOT NULL,
        category TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        unit TEXT NOT NULL,
        weightKg REAL,
        sourceWarehouse TEXT NOT NULL,
        destinationCamp TEXT NOT NULL,
        donorName TEXT NOT NULL,
        assignedVolunteer TEXT NOT NULL DEFAULT 'Unassigned',
        priority TEXT NOT NULL DEFAULT 'normal',
        currentStatus TEXT NOT NULL DEFAULT 'Registered',
        instructions TEXT NOT NULL DEFAULT '',
        registeredAt INTEGER NOT NULL,
        updatedAt INTEGER NOT NULL,
        latestLat REAL,
        latestLng REAL,
        latestLocationAt INTEGER,
        receivedQuantity INTEGER,
        damagedQuantity INTEGER NOT NULL DEFAULT 0,
        missingQuantity INTEGER NOT NULL DEFAULT 0,
        confirmedBy TEXT,
        confirmedAt INTEGER,
        confirmationRemarks TEXT,
        distributedQuantity INTEGER NOT NULL DEFAULT 0,
        linkedBeaconId TEXT
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_relief_pkg_status ON relief_packages (currentStatus, updatedAt DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_relief_pkg_beacon ON relief_packages (linkedBeaconId)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS package_history (
        id TEXT PRIMARY KEY,
        trackingId TEXT NOT NULL,
        previousStatus TEXT,
        newStatus TEXT NOT NULL,
        updatedBy TEXT NOT NULL,
        updatedRole TEXT NOT NULL,
        latitude REAL,
        longitude REAL,
        notes TEXT NOT NULL DEFAULT '',
        timestamp INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_pkg_history_tracking ON package_history (trackingId, timestamp ASC)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS package_distributions (
        id TEXT PRIMARY KEY,
        trackingId TEXT NOT NULL,
        quantityDistributed INTEGER NOT NULL,
        remainingStock INTEGER NOT NULL,
        beneficiariesCount INTEGER NOT NULL DEFAULT 0,
        campName TEXT NOT NULL,
        recordedBy TEXT NOT NULL,
        remarks TEXT NOT NULL DEFAULT '',
        timestamp INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_pkg_dist_tracking ON package_distributions (trackingId, timestamp DESC)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS package_sync_queue (
        trackingId TEXT PRIMARY KEY,
        queuedAt INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createPackageTables(db);
      return;
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE relief_packages ADD COLUMN linkedBeaconId TEXT',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_relief_pkg_beacon ON relief_packages (linkedBeaconId)',
      );
    }
    if (oldVersion < 4) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS package_sync_queue (
          trackingId TEXT PRIMARY KEY,
          queuedAt INTEGER NOT NULL
        )
      ''');
    }
  }

  /// Close the database connection.
  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
