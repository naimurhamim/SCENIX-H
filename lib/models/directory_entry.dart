/// Represents a single folder or file entry inside an HTTP Open Directory server.
class DirectoryEntry {
  const DirectoryEntry({
    required this.name,
    required this.url,
    required this.isDirectory,
    this.sizeLabel,
    this.modifiedLabel,
  });

  final String name;
  final String url;
  final bool isDirectory;
  final String? sizeLabel;
  final String? modifiedLabel;
}
