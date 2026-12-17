import 'package:cloud_firestore/cloud_firestore.dart';

typedef LocalRecord = Map<String, dynamic>;
typedef LocalCollections = Map<String, Map<String, LocalRecord>>;

const localModules = ['students', 'attendance', 'fees', 'marks'];

class LocalDocument {
  final String id;
  final LocalRecord _data;
  LocalDocument(this.id, LocalRecord data) : _data = Map.of(data);
  LocalRecord data() => Map.of(_data);
  dynamic operator [](String key) => _data[key];
}

class LocalSnapshot {
  final List<LocalDocument> docs;
  LocalSnapshot(this.docs);
  int get size => docs.length;
}

class LocalPatch {
  final String collection;
  final String id;
  final LocalRecord? data;
  final bool merge;
  const LocalPatch(this.collection, this.id, this.data, {this.merge = true});

  LocalRecord toMap() => {
    'collection': collection, 'id': id, 'data': data, 'merge': merge,
  };

  factory LocalPatch.fromMap(Map map) => LocalPatch(
    map['collection'] as String, map['id'] as String,
    map['data'] == null ? null : Map<String, dynamic>.from(map['data'] as Map),
    merge: map['merge'] == true,
  );
}

LocalCollections emptyCollections() => {
  for (final module in localModules) module: <String, LocalRecord>{},
};

LocalCollections copyCollections(LocalCollections source) => {
  for (final e in source.entries) e.key: {
    for (final row in e.value.entries) row.key: Map<String, dynamic>.of(row.value),
  },
};

void applyPatches(LocalCollections data, Iterable<LocalPatch> patches) {
  for (final p in patches) {
    final records = data.putIfAbsent(p.collection, () => {});
    if (p.data == null) {
      records.remove(p.id);
    } else {
      records[p.id] = p.merge
          ? {...?records[p.id], ...p.data!}
          : Map.of(p.data!);
    }
  }
}

dynamic encodeLocal(dynamic value) {
  if (value is Timestamp) {
    return {'__edumanage_timestamp__': value.millisecondsSinceEpoch};
  }
  if (value is DateTime) {
    return {'__edumanage_timestamp__': value.millisecondsSinceEpoch};
  }
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), encodeLocal(v)));
  }
  if (value is Iterable) return value.map(encodeLocal).toList();
  if (value == null || value is num || value is bool || value is String) return value;
  throw StateError('Unsupported offline field type: ${value.runtimeType}');
}

dynamic decodeLocal(dynamic value) {
  if (value is Map) {
    if (value.length == 1 && value.containsKey('__edumanage_timestamp__')) {
      return Timestamp.fromMillisecondsSinceEpoch(
          (value['__edumanage_timestamp__'] as num).toInt());
    }
    return value.map<String, dynamic>((k, v) =>
        MapEntry(k.toString(), decodeLocal(v)));
  }
  if (value is List) return value.map(decodeLocal).toList();
  return value;
}

int? parseLocalRoll(dynamic value) {
  if (value is num) {
    if (!value.isFinite || value <= 0 || value > 2147483647 ||
        value != value.truncate()) return null;
    return value.toInt();
  }
  final text = value?.toString().trim() ?? '';
  if (!RegExp(r'^[0-9]+$').hasMatch(text)) return null;
  final roll = int.tryParse(text, radix: 10);
  return roll != null && roll > 0 && roll <= 2147483647 ? roll : null;
}
