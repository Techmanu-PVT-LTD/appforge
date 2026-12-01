/// A Flutter project the user builds with AppForge.
///
/// On Android [path] is the absolute folder on disk. On web the files live in
/// IndexedDB keyed by [id] and [path] is null.
class Project {
  const Project({
    required this.id,
    required this.name,
    this.path,
    this.githubRepo,
    this.githubBranch = 'main',
  });

  final String id;
  final String name;
  final String? path;

  /// `owner/name` of the linked GitHub repository, if any.
  final String? githubRepo;
  final String githubBranch;

  Project copyWith({String? name, String? githubRepo, String? githubBranch}) {
    return Project(
      id: id,
      name: name ?? this.name,
      path: path,
      githubRepo: githubRepo ?? this.githubRepo,
      githubBranch: githubBranch ?? this.githubBranch,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'githubRepo': githubRepo,
    'githubBranch': githubBranch,
  };

  factory Project.fromJson(Map<String, Object?> json) => Project(
    id: json['id']! as String,
    name: json['name']! as String,
    path: json['path'] as String?,
    githubRepo: json['githubRepo'] as String?,
    githubBranch: (json['githubBranch'] as String?) ?? 'main',
  );
}
