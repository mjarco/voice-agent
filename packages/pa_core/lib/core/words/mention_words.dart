import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

/// A stretch of a text; [target] is what its words open, null for plain ones.
typedef MentionPiece = ({String text, MentionRef? target});

final _wordChar = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

bool _whole(String text, int start, int end) {
  bool word(int i) =>
      i >= 0 && i < text.length && _wordChar.hasMatch(text.substring(i, i + 1));
  return !(word(start - 1) && word(start)) && !(word(end - 1) && word(end));
}

/// Whether [label] stands in [text] as whole words.
bool standsIn(String text, String label) {
  if (label.isEmpty) return false;
  for (var i = text.indexOf(label); i >= 0; i = text.indexOf(label, i + 1)) {
    if (_whole(text, i, i + label.length)) return true;
  }
  return false;
}

/// [text] cut where the words of [links] stand, as personal-agent found them
/// ([Mention.found]); whole words only, the longest first.
List<MentionPiece> cutByMentions(String text, List<Mention> links) {
  final words = <String, MentionRef>{
    for (final l in links)
      for (final f in l.found) f: l.target,
  };
  final byLength = words.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final out = <MentionPiece>[];
  var plain = 0;
  var i = 0;
  while (i < text.length) {
    final hit = byLength
        .where((w) => text.startsWith(w, i) && _whole(text, i, i + w.length))
        .firstOrNull;
    if (hit == null) {
      i++;
      continue;
    }
    if (plain < i) out.add((text: text.substring(plain, i), target: null));
    out.add((text: hit, target: words[hit]));
    i += hit.length;
    plain = i;
  }
  if (plain < text.length) {
    out.add((text: text.substring(plain), target: null));
  }
  return out;
}

/// What is left as it is in markdown: code, links, images and addresses.
final _kept = RegExp(
  r'(`+)[\s\S]*?\1|!?\[[^\]]*\](?:\([^)]*\)|\[[^\]]*\])|^ *\[[^\]]*\]:.*$'
  r'|<[^>]*>|https?://\S+',
  multiLine: true,
);

/// What would break a markdown link, or what stands around it.
final _unfit = RegExp(r'[\n*_`\[\]\\]');

/// Markdown [text] with the words of [links] as links (`pa:matter/…`).
String markdownWithMentions(String text, List<Mention> links) {
  if (links.isEmpty) return text;
  String linked(String s) => [
    for (final p in cutByMentions(s, links))
      if (p.target case final t? when !p.text.contains(_unfit))
        '[${p.text}](pa:${t.kind}/${t.id})'
      else
        p.text,
  ].join();
  return text.splitMapJoin(_kept, onMatch: (m) => m[0]!, onNonMatch: linked);
}

/// The markdown of a link to [target] in the file at [from]: another file by
/// its relative place, as every link between files, a thing by its id.
String mentionInFile(String from, MentionRef target) {
  final label = target.name
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r'[\[\]\\]'), (m) => '\\${m[0]}');
  return target.kind == MentionRef.file
      ? '[$label](${relativeTreeLink(from, target.id)})'
      : '[$label](pa:${target.kind}/${target.id})';
}

/// A file's name without the ending of a note.
String mentionFileName(String path) {
  final name = baseTreeName(path);
  return isMarkdownName(name) ? name.substring(0, name.lastIndexOf('.')) : name;
}

/// What a kind is called where its name alone would not tell.
String mentionKindPl(String kind) => switch (kind) {
  MentionRef.matter => 'Sprawa',
  MentionRef.commitment => 'Zadanie',
  MentionRef.recipe => 'Przepis',
  MentionRef.file => 'Plik',
  MentionRef.pin => 'Pinezka',
  MentionRef.shopping => 'Zakupy',
  MentionRef.conversation => 'Rozmowa',
  _ => '',
};

final _href = RegExp(r'^pa:([a-z]+)/([A-Za-z0-9_-]+)$');

/// The thing a markdown link opens, `pa:matter/…`; null for another link.
MentionRef? mentionOfHref(String href) => switch (_href.firstMatch(href)) {
  final m? => MentionRef(m[1]!, m[2]!),
  null => null,
};
