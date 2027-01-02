/// [json] without the map entries whose key is in [keys], at any depth.
///
/// Fakes use it to drop the picture fields of saved answers, so a widget test
/// never asks the network for a picture.
Object? withoutKeys(Object? json, Set<String> keys) {
  if (json is Map) {
    return <String, dynamic>{
      for (final e in json.entries)
        if (!keys.contains(e.key)) '${e.key}': withoutKeys(e.value, keys),
    };
  }
  if (json is List) return [for (final e in json) withoutKeys(e, keys)];
  return json;
}
