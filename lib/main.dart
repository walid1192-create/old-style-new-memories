import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OldMemoriesApp());
}

const Color paper = Color(0xFFFFF8E9);
const Color parchment = Color(0xFFF0E1C5);
const Color leather = Color(0xFF593923);
const Color leatherDark = Color(0xFF302016);
const Color gold = Color(0xFFB58A4A);
const Color ink = Color(0xFF33251B);

class OldMemoriesApp extends StatelessWidget {
  const OldMemoriesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OLD STYLE NEW MEMORIES',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: parchment,
        colorScheme: ColorScheme.fromSeed(seedColor: leather),
        fontFamily: 'Georgia',
      ),
      home: const MemoryBookHome(),
    );
  }
}

class MemoryAlbum {
  final String id;
  final String name;
  final List<String> assetIds;
  const MemoryAlbum(this.id, this.name, this.assetIds);

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'assetIds': assetIds,
  };

  factory MemoryAlbum.fromJson(Map<String, dynamic> json) => MemoryAlbum(
    json['id'] as String,
    json['name'] as String,
    List<String>.from(json['assetIds'] ?? const []),
  );
}

class MemoryBookHome extends StatefulWidget {
  const MemoryBookHome({super.key});

  @override
  State<MemoryBookHome> createState() => _MemoryBookHomeState();
}

class _MemoryBookHomeState extends State<MemoryBookHome> {
  List<AssetEntity> photos = [];
  List<MemoryAlbum> albums = [];
  Set<String> favorites = {};
  Set<String> selected = {};
  bool loading = true;
  bool denied = false;
  bool dark = false;
  int tab = 0;
  String search = '';
  int selectedBookIndex = 0;

  Color get page => dark ? const Color(0xFF241B15) : paper;
  Color get textColor => dark ? paper : ink;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    favorites = (prefs.getStringList('favorites') ?? []).toSet();
    dark = prefs.getBool('dark_mode') ?? false;
    final raw = prefs.getStringList('memory_albums') ?? [];
    albums = raw.map((s) {
      try {
        return MemoryAlbum.fromJson(jsonDecode(s) as Map<String, dynamic>);
      } catch (_) {
        return const MemoryAlbum('', '', []);
      }
    }).where((a) => a.id.isNotEmpty).toList();
    if (mounted) setState(() {});
    await loadPhotos();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('favorites', favorites.toList());
    await prefs.setBool('dark_mode', dark);
    await prefs.setStringList('memory_albums', albums.map((a) {
      // Encode JSON safely without adding another dependency.
      return jsonEncode(a.toJson());
    }).toList());
  }

  Future<void> loadPhotos() async {
    if (mounted) setState(() { loading = true; denied = false; });
    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.hasAccess) {
        if (mounted) setState(() { denied = true; loading = false; });
        return;
      }
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: true,
      );
      final result = paths.isEmpty
          ? <AssetEntity>[]
          : await paths.first.getAssetListPaged(page: 0, size: 500);
      if (!mounted) return;
      setState(() { photos = result; loading = false; });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  List<AssetEntity> get visiblePhotos {
    Iterable<AssetEntity> list = photos;
    if (tab == 2) list = list.where((p) => favorites.contains(p.id));
    if (search.trim().isNotEmpty) {
      final q = search.toLowerCase();
      list = list.where((p) =>
        (p.title ?? '').toLowerCase().contains(q) ||
        p.createDateTime.toString().contains(q));
    }
    return list.toList();
  }

  Future<void> toggleFavorite(AssetEntity asset) async {
    setState(() {
      if (!favorites.add(asset.id)) favorites.remove(asset.id);
    });
    await _save();
  }

  Future<void> createAlbum() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Create a memory album'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Album name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('CREATE'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    setState(() => albums.add(MemoryAlbum(
      DateTime.now().microsecondsSinceEpoch.toString(), name, const [],
    )));
    await _save();
  }

  Future<void> openAlbum(MemoryAlbum album) async {
    final ids = album.assetIds.toSet();
    final items = photos.where((p) => ids.contains(p.id)).toList();
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => AlbumPage(
        album: album,
        photos: items,
        allPhotos: photos,
        onChanged: (updated) async {
          final i = albums.indexWhere((a) => a.id == updated.id);
          if (i >= 0) albums[i] = updated;
          await _save();
          if (mounted) setState(() {});
        },
      ),
    ));
  }

  Future<void> shareSelected() async {
    final files = <XFile>[];
    for (final p in photos.where((p) => selected.contains(p.id))) {
      final file = await p.file;
      if (file != null) files.add(XFile(file.path));
    }
    if (files.isEmpty) return;
    await SharePlus.instance.share(ShareParams(
      title: 'OLD STYLE NEW MEMORIES',
      text: 'A memory worth keeping.',
      files: files,
    ));
    if (mounted) setState(() => selected.clear());
  }

  Future<void> deleteSelected() async {
    if (selected.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Delete selected photos?'),
        content: Text('This will delete ${selected.length} photo(s) from your device. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade800),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final ids = selected.toList();
    try {
      await PhotoManager.editor.deleteWithIds(ids);
      selected.clear();
      await loadPhotos();
    } catch (_) {
      if (mounted) _message('Could not delete these photos. Check photo permissions.');
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  void openViewer(AssetEntity asset, List<AssetEntity> source) {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => PhotoBookViewer(
        photos: source,
        initialIndex: source.indexOf(asset),
        favoriteIds: favorites,
        onFavorite: (p) => toggleFavorite(p),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final list = visiblePhotos;
    return Scaffold(
      backgroundColor: dark ? leatherDark : parchment,
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: loading
              ? const Center(child: CircularProgressIndicator(color: gold))
              : denied
                ? _permissionPage()
                : tab == 4
                  ? _settingsPage()
                  : tab == 1
                    ? _albumsPage()
                    : _bookPage(list),
          ),
          _bottomBar(),
        ]),
      ),
    );
  }

  Widget _bookPage(List<AssetEntity> list) {
    if (selectedBookIndex >= list.length) selectedBookIndex = 0;
    final AssetEntity? current = list.isEmpty ? null : list[selectedBookIndex];
    final Color cream = dark ? const Color(0xFF35291F) : const Color(0xFFFFF4DC);
    final Color inkBook = dark ? paper : const Color(0xFF4A2E1A);

    Widget goldButton(IconData icon, VoidCallback action, {double size = 42}) =>
      Material(
        color: const Color(0xFF593319),
        shape: const CircleBorder(side: BorderSide(color: Color(0xFFE5B85F), width: 2)),
        elevation: 5,
        child: InkWell(customBorder: const CircleBorder(), onTap: action,
          child: SizedBox(width: size, height: size, child: Icon(icon, color: const Color(0xFFFFE5A6), size: size * .55))),
      );

    Widget framed(Widget child, {double padding = 5}) => Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: const Color(0xFFFFE9BC),
        border: Border.all(color: const Color(0xFFB88642), width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(1, 3))],
      ),
      child: Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(border: Border.all(color: const Color(0xFFD9B879))), child: child),
    );

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxHeight < 650;
      return Container(
        margin: const EdgeInsets.fromLTRB(7, 5, 7, 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF75472B), Color(0xFF321D12), Color(0xFF6A3E25)]),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFD6A653), width: 2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 5))],
        ),
        child: Column(children: [
          Container(
            margin: const EdgeInsets.all(7), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF442515), Color(0xFF75472A), Color(0xFF3B2115)]),
              borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0xFFD5A34F), width: 1.5),
              boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 5, offset: Offset(0, 3))]),
            child: Row(children: [
              goldButton(Icons.home_rounded, () => setState(() { tab = 0; search = ''; }), size: 38),
              const SizedBox(width: 9),
              const Expanded(child: Column(children: [
                Text('OLD STYLE', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFFD982), fontFamily: 'Georgia', fontWeight: FontWeight.bold, fontSize: 19, letterSpacing: 2, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
                Text('NEW MEMORIES', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFFE8B4), fontFamily: 'Georgia', fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 3)),
              ])),
              goldButton(Icons.star_rounded, () => setState(() => tab = 2), size: 38),
              const SizedBox(width: 7),
              goldButton(Icons.settings, () => setState(() => tab = 4), size: 38),
            ]),
          ),
          Expanded(child: Container(
            margin: const EdgeInsets.fromLTRB(5, 1, 5, 3),
            decoration: BoxDecoration(
              color: cream,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFB9874B), width: 3),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 9, offset: Offset(0, 4))],
            ),
            child: list.isEmpty
              ? Center(child: Text('Your memory book is waiting for its first picture.', textAlign: TextAlign.center, style: TextStyle(color: inkBook, fontSize: 16)))
              : Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(10, 7, 10, 4), child: Row(children: [
                  Expanded(child: Text(tab == 2 ? 'TREASURED MOMENTS' : 'A BOOK OF MEMORIES', style: TextStyle(color: inkBook, fontWeight: FontWeight.bold, letterSpacing: 1.5, fontSize: 12))),
                  Text('${list.length} photos', style: const TextStyle(color: Color(0xFF9A6A32), fontSize: 11)),
                ])),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 9), child: SizedBox(height: 38, child: TextField(
                  onChanged: (v) => setState(() { search = v; selectedBookIndex = 0; }),
                  style: TextStyle(color: inkBook, fontSize: 13),
                  decoration: InputDecoration(hintText: 'Search your memories...', hintStyle: const TextStyle(fontSize: 12), prefixIcon: const Icon(Icons.search, color: Color(0xFF9A6A32), size: 19),
                    filled: true, fillColor: dark ? leatherDark : const Color(0xFFF4E4C6), contentPadding: EdgeInsets.zero,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide.none)),
                ))),
                Expanded(child: Padding(
                  padding: const EdgeInsets.fromLTRB(7, 7, 7, 8),
                  child: Row(children: [
                    Expanded(flex: 5, child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: dark ? const Color(0xFF46372A) : const Color(0xFFF5E7CA), border: Border.all(color: const Color(0xFFD5B77C)), borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(2, 1))]),
                      child: GridView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 6, mainAxisSpacing: 7, childAspectRatio: .82),
                        itemCount: 4,
                        itemBuilder: (_, slot) {
                          final idx = (selectedBookIndex + slot) % list.length;
                          final asset = list[idx];
                          return GestureDetector(onTap: () => setState(() => selectedBookIndex = idx),
                            onLongPress: () => setState(() => selected.add(asset.id)),
                            child: Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(color: const Color(0xFFFFF9E9), border: Border.all(color: idx == selectedBookIndex ? const Color(0xFFE0A52F) : const Color(0xFFB9955E), width: idx == selectedBookIndex ? 3 : 1.3), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(1, 2))]),
                              child: Stack(fit: StackFit.expand, children: [AssetThumb(asset: asset), if (favorites.contains(asset.id)) const Positioned(right: 2, top: 2, child: Icon(Icons.favorite, color: Colors.red, size: 15))])));
                        },
                      ),
                    )),
                    const SizedBox(width: 5),
                    Expanded(flex: 7, child: Stack(alignment: Alignment.center, children: [
                      Container(width: double.infinity, height: double.infinity, padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(color: const Color(0xFFFFF8E9), border: Border.all(color: const Color(0xFFD3B477), width: 2), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(1, 3))]),
                        child: framed(
                          ClipRect(
                            child: FutureBuilder<File?>(
                              future: current!.file,
                              builder: (_, snap) => snap.hasData
                                  ? Image.file(snap.data!, fit: BoxFit.contain, width: double.infinity, height: double.infinity)
                                  : const Center(child: CircularProgressIndicator(color: gold)),
                            ),
                          ),
                          padding: 3,
                        ),
                      ),
                      Positioned(left: -1, child: goldButton(Icons.chevron_left, () => setState(() => selectedBookIndex = (selectedBookIndex - 1 + list.length) % list.length), size: 34)),
                      Positioned(right: -1, child: goldButton(Icons.chevron_right, () => setState(() => selectedBookIndex = (selectedBookIndex + 1) % list.length), size: 34)),
                      Positioned(top: 2, right: 2, child: goldButton(Icons.zoom_in, () => openViewer(current!, list), size: 31)),
                    ])),
                  ]),
                )),
              ]),
          )),
          Padding(padding: EdgeInsets.fromLTRB(6, compact ? 3 : 6, 6, 5), child: Row(children: [
            _toolTile(Icons.auto_fix_high, 'Photo tools', const Color(0xFF6942A1), () => _message('Advanced AI enhancement is not connected yet.')),
            _toolTile(Icons.palette, 'Filters', const Color(0xFF376A3C), () => _message('Photo filters will be added as real offline editing tools.')),
            _toolTile(Icons.crop_rotate, 'Edit', const Color(0xFF315B83), () => current == null ? null : openViewer(current, list)),
            _toolTile(Icons.download, 'Save', const Color(0xFF8B5A20), () => _message('The original photo is already saved in your phone gallery.')),
            _toolTile(Icons.share, 'Share', const Color(0xFF376A3C), () async {
              if (current != null) { final f = await current.file; if (f != null) await SharePlus.instance.share(ShareParams(files: [XFile(f.path)])); }
            }),
          ])),
          Container(margin: const EdgeInsets.fromLTRB(7, 0, 7, 7), padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
            decoration: BoxDecoration(color: const Color(0xFFFFEBC9), borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0xFFC99A56))),
            child: Row(children: [
              _miniTool(Icons.auto_awesome, 'Enhance', () => _message('AI enhancement requires an image-processing service; it is not falsely presented as active.')),
              _miniTool(Icons.history, 'Restore', () => _message('Old-photo restoration is not available offline yet.')),
              _miniTool(Icons.image, 'Background', () => _message('Background replacement is not connected yet.')),
              _miniTool(Icons.layers_clear, 'Remove BG', () => _message('Background removal is not connected yet.')),
              _miniTool(Icons.mood, 'Art effects', () => _message('Artistic effects will be added with the photo editor.')),
            ]),
          ),
        ]),
      );
    });
  }

  Widget _toolTile(IconData icon, String label, Color color, VoidCallback action) => Expanded(child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Material(color: color, elevation: 3, borderRadius: BorderRadius.circular(9), child: InkWell(borderRadius: BorderRadius.circular(9), onTap: action,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: Colors.white, size: 20), const SizedBox(height: 3), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold))])))),
  ));

  Widget _miniTool(IconData icon, String label, VoidCallback action) => Expanded(child: InkWell(onTap: action, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: const Color(0xFF684321), size: 19), const SizedBox(height: 3), Text(label, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(color: Color(0xFF56351D), fontSize: 8, fontWeight: FontWeight.bold))]))));

  Widget _albumsPage() {
    return Container(
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: page, borderRadius: BorderRadius.circular(18), border: Border.all(color: gold)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('YOUR MEMORY BOOKS', style: TextStyle(color: textColor, fontWeight: FontWeight.bold, letterSpacing: 2, fontSize: 18)),
        const SizedBox(height: 5),
        const Text('Collect your moments in personal albums.', style: TextStyle(color: gold, fontStyle: FontStyle.italic)),
        const SizedBox(height: 12),
        Row(children: [
          _albumCard('All Memories', photos.length, Icons.photo_library, () => setState(() => tab = 0)),
          _albumCard('Favorites', favorites.length, Icons.favorite, () => setState(() => tab = 2)),
        ]),
        const SizedBox(height: 10),
        Expanded(child: GridView.builder(
          itemCount: albums.length + 1,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.05),
          itemBuilder: (context, i) {
            if (i == albums.length) {
              return InkWell(onTap: createAlbum, child: _bookTile('New Album', 0, Icons.add, true));
            }
            final a = albums[i];
            final count = a.assetIds.where((id) => photos.any((p) => p.id == id)).length;
            return InkWell(
              onTap: () => openAlbum(a),
              onLongPress: () => _albumMenu(a),
              child: _bookTile(a.name, count, Icons.menu_book, false),
            );
          },
        )),
      ]),
    );
  }

  Widget _albumCard(String name, int count, IconData icon, VoidCallback onTap) =>
    Expanded(child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(onTap: onTap, child: _bookTile(name, count, icon, false)),
    ));

  Widget _bookTile(String name, int count, IconData icon, bool add) {
    return Container(
      decoration: BoxDecoration(
        color: add ? leather : const Color(0xFF6A472E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gold, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(2, 3))],
      ),
      padding: const EdgeInsets.all(10),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: add ? parchment : const Color(0xFFFFD98C), size: 36),
        const SizedBox(height: 8),
        Text(name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: paper, fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 3),
        Text(add ? 'Create a book' : '$count memories', style: const TextStyle(color: parchment, fontSize: 10)),
      ]),
    );
  }

  Future<void> _albumMenu(MemoryAlbum album) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.edit), title: const Text('Rename album'), onTap: () => Navigator.pop(ctx, 'rename')),
        ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete album'), onTap: () => Navigator.pop(ctx, 'delete')),
      ])),
    );
    if (action == 'delete') {
      setState(() => albums.removeWhere((a) => a.id == album.id));
      await _save();
    } else if (action == 'rename') {
      final c = TextEditingController(text: album.name);
      final name = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Rename album'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ));
      if (name != null && name.isNotEmpty) {
        final i = albums.indexWhere((a) => a.id == album.id);
        if (i >= 0) albums[i] = MemoryAlbum(album.id, name, album.assetIds);
        await _save();
        if (mounted) setState(() {});
      }
    }
  }

  Widget _settingsPage() => Container(
    margin: const EdgeInsets.all(10),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: page, borderRadius: BorderRadius.circular(18), border: Border.all(color: gold)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('BOOK SETTINGS', style: TextStyle(color: textColor, fontSize: 19, fontWeight: FontWeight.bold, letterSpacing: 2)),
      const SizedBox(height: 20),
      SwitchListTile(
        value: dark,
        activeColor: gold,
        title: Text('Night reading mode', style: TextStyle(color: textColor)),
        secondary: const Icon(Icons.dark_mode, color: gold),
        onChanged: (v) async { setState(() => dark = v); await _save(); },
      ),
      ListTile(
        leading: const Icon(Icons.refresh, color: gold),
        title: Text('Refresh gallery', style: TextStyle(color: textColor)),
        onTap: loadPhotos,
      ),
      const Spacer(),
      Center(child: Text('OLD STYLE NEW MEMORIES\nVersion 2.1', textAlign: TextAlign.center,
        style: TextStyle(color: textColor, height: 1.8, letterSpacing: 1))),
    ]),
  );

  Widget _permissionPage() => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Icon(Icons.photo_library_outlined, color: gold, size: 60),
      const SizedBox(height: 16),
      Text('YOUR MEMORIES ARE WAITING', style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Text('Allow photo access to build your memory book.', textAlign: TextAlign.center, style: TextStyle(color: textColor)),
      const SizedBox(height: 16),
      FilledButton(onPressed: () async { await PhotoManager.openSetting(); await loadPhotos(); },
        child: const Text('OPEN SETTINGS')),
    ]),
  ));

  Widget _bottomBar() => Container(
    margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
    decoration: BoxDecoration(
      color: leatherDark,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: gold, width: 1.2),
    ),
    child: Row(children: [
      _navItem(0, Icons.home, 'Home'),
      _navItem(1, Icons.menu_book, 'Albums'),
      _navItem(2, Icons.star, 'Saved'),
      _navItem(4, Icons.settings, 'Settings'),
    ]),
  );

  Widget _navItem(int index, IconData icon, String label) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() { tab = index; search = ''; selected.clear(); }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: tab == index ? const Color(0xFFFFD477) : parchment, size: 22),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(color: tab == index ? const Color(0xFFFFD477) : parchment, fontSize: 10)),
        ]),
      ),
    ),
  );
}

class AssetThumb extends StatelessWidget {
  final AssetEntity asset;
  const AssetThumb({super.key, required this.asset});

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: asset.thumbnailDataWithSize(const ThumbnailSize(420, 420)),
    builder: (context, snapshot) {
      if (snapshot.data != null) {
        return Image.memory(snapshot.data!, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
      }
      return Container(color: parchment, child: const Icon(Icons.image_outlined, color: gold));
    },
  );
}

class AlbumPage extends StatefulWidget {
  final MemoryAlbum album;
  final List<AssetEntity> photos;
  final List<AssetEntity> allPhotos;
  final Future<void> Function(MemoryAlbum) onChanged;
  const AlbumPage({super.key, required this.album, required this.photos, required this.allPhotos, required this.onChanged});

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  late Set<String> ids;
  @override
  void initState() { super.initState(); ids = widget.album.assetIds.toSet(); }

  Future<void> addPhotos() async {
    // Start with the album's current contents so the same picker can add
    // and remove photos without creating duplicate entries.
    final chosen = ids.toSet();
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Choose memories'),
        content: SizedBox(width: double.maxFinite, height: 360, child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 5, mainAxisSpacing: 5),
          itemCount: widget.allPhotos.length,
          itemBuilder: (_, i) {
            final p = widget.allPhotos[i];
            final checked = chosen.contains(p.id);
            return GestureDetector(
              onTap: () => refresh(() {
                if (chosen.contains(p.id)) {
                  chosen.remove(p.id);
                } else {
                  chosen.add(p.id);
                }
              }),
              child: Stack(fit: StackFit.expand, children: [
                AssetThumb(asset: p),
                if (checked) Container(color: gold.withOpacity(.35), child: const Icon(Icons.check_circle, color: Colors.white)),
              ]),
            );
          },
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('ADD SELECTED')),
        ],
      ),
    ));
    if (chosen.length != ids.length || !chosen.containsAll(ids)) {
      setState(() {
        ids = chosen;
      });
      await widget.onChanged(
        MemoryAlbum(widget.album.id, widget.album.name, ids.toList()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.allPhotos.where((p) => ids.contains(p.id)).toList();
    return Scaffold(
      backgroundColor: parchment,
      appBar: AppBar(
        backgroundColor: leather,
        foregroundColor: paper,
        title: Text(widget.album.name),
        actions: [IconButton(onPressed: addPhotos, icon: const Icon(Icons.add_photo_alternate))],
      ),
      body: Container(
        margin: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: paper, border: Border.all(color: gold), borderRadius: BorderRadius.circular(12)),
        child: items.isEmpty
          ? const Center(child: Text('This book is empty. Add your first memories.'))
          : GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8),
            itemCount: items.length,
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PhotoBookViewer(
                photos: items, initialIndex: i, favoriteIds: {}, onFavorite: (_) async {},
              ))),
              child: Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(border: Border.all(color: gold)), child: AssetThumb(asset: items[i])),
            ),
          ),
      ),
    );
  }
}

class PhotoBookViewer extends StatefulWidget {
  final List<AssetEntity> photos;
  final int initialIndex;
  final Set<String> favoriteIds;
  final Future<void> Function(AssetEntity) onFavorite;
  const PhotoBookViewer({super.key, required this.photos, required this.initialIndex, required this.favoriteIds, required this.onFavorite});

  @override
  State<PhotoBookViewer> createState() => _PhotoBookViewerState();
}

class _PhotoBookViewerState extends State<PhotoBookViewer> {
  late final PageController controller;
  late int index;
  late Set<String> favoriteIds;
  Timer? timer;
  bool playing = false;

  @override
  void initState() {
    super.initState();
    index = widget.initialIndex;
    favoriteIds = Set<String>.from(widget.favoriteIds);
    controller = PageController(initialPage: index);
  }

  @override
  void dispose() { timer?.cancel(); controller.dispose(); super.dispose(); }

  void slideshow() {
    if (playing) {
      timer?.cancel();
      setState(() => playing = false);
    } else {
      setState(() => playing = true);
      timer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (index < widget.photos.length - 1) {
          controller.nextPage(duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
        } else {
          controller.animateToPage(0, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.photos[index];
    return Scaffold(
      backgroundColor: leatherDark,
      appBar: AppBar(
        backgroundColor: leatherDark,
        foregroundColor: paper,
        title: Text('${index + 1} / ${widget.photos.length}'),
        actions: [
          IconButton(onPressed: slideshow, icon: Icon(playing ? Icons.pause : Icons.slideshow)),
          IconButton(
            onPressed: () async {
              await widget.onFavorite(asset);
              if (!mounted) return;
              setState(() {
                if (favoriteIds.contains(asset.id)) {
                  favoriteIds.remove(asset.id);
                } else {
                  favoriteIds.add(asset.id);
                }
              });
            },
            icon: Icon(
              favoriteIds.contains(asset.id)
                  ? Icons.favorite
                  : Icons.favorite_border,
              color: Colors.redAccent,
            ),
          ),
          IconButton(onPressed: () async {
            final file = await asset.file;
            if (file != null) await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
          }, icon: const Icon(Icons.share)),
        ],
      ),
      body: PageView.builder(
        controller: controller,
        itemCount: widget.photos.length,
        onPageChanged: (v) => setState(() => index = v),
        itemBuilder: (_, i) => FutureBuilder(
          future: widget.photos[i].file,
          builder: (_, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: gold));
            return Center(child: InteractiveViewer(
              minScale: .8, maxScale: 5,
              child: Image.file(snap.data!, fit: BoxFit.contain, width: double.infinity),
            ));
          },
        ),
      ),
      bottomNavigationBar: Container(
        color: leatherDark,
        padding: const EdgeInsets.all(12),
        child: Text(widget.photos[index].createDateTime.toLocal().toString().split('.').first,
          textAlign: TextAlign.center, style: const TextStyle(color: parchment)),
      ),
    );
  }
}
