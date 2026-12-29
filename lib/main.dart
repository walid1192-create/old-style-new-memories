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
    if (list.isNotEmpty && selectedBookIndex >= list.length) selectedBookIndex = 0;
    final AssetEntity? current = list.isEmpty ? null : list[selectedBookIndex];
    const leatherEdge = Color(0xFF3B2115);
    const leatherMid = Color(0xFF70452B);
    const antiqueGold = Color(0xFFD5AD68);
    const pageCream = Color(0xFFFFF5E2);
    const pageInk = Color(0xFF54351F);

    Widget roundControl(IconData icon, VoidCallback onTap, {double size = 38}) {
      return Material(
        color: const Color(0xFF56331F),
        shape: const CircleBorder(side: BorderSide(color: antiqueGold, width: 1.5)),
        elevation: 3,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: const Color(0xFFFFE8B5), size: size * .53),
          ),
        ),
      );
    }

    Widget photoFrame(AssetEntity asset, int index, {bool large = false}) {
      final active = index == selectedBookIndex;
      return GestureDetector(
        onTap: () => setState(() => selectedBookIndex = index),
        onLongPress: () => setState(() {
          if (!selected.add(asset.id)) selected.remove(asset.id);
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.all(large ? 7 : 4),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFCF3),
            border: Border.all(
              color: active ? const Color(0xFFB77A25) : const Color(0xFFC6A878),
              width: active ? 2.5 : 1.2,
            ),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(1, 3)),
            ],
          ),
          child: Stack(fit: StackFit.expand, children: [
            AssetThumb(asset: asset),
            if (favorites.contains(asset.id))
              const Positioned(
                right: 3, top: 3,
                child: Icon(Icons.favorite, color: Color(0xFFB52E35), size: 17),
              ),
            if (selected.contains(asset.id))
              Container(
                color: Colors.black38,
                child: const Center(child: Icon(Icons.check_circle, color: Colors.white, size: 27)),
              ),
          ]),
        ),
      );
    }

    Widget bookPageSurface({required Widget child, bool left = false}) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: left ? Alignment.centerLeft : Alignment.centerRight,
            end: left ? Alignment.centerRight : Alignment.centerLeft,
            colors: left
                ? const [Color(0xFFEAD8B5), pageCream, Color(0xFFFFF8E9)]
                : const [Color(0xFFFFF8E9), pageCream, Color(0xFFEAD8B5)],
          ),
          border: Border.all(color: const Color(0xFFC49A5B), width: 1.2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 7, offset: Offset(0, 3))],
        ),
        child: child,
      );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxHeight < 690;
      return Container(
        margin: const EdgeInsets.fromLTRB(6, 5, 6, 5),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF805536), leatherEdge, leatherMid, leatherEdge],
          ),
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: antiqueGold, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 13, offset: Offset(0, 5))],
        ),
        child: Column(children: [
          // Leather title plaque
          Container(
            margin: const EdgeInsets.fromLTRB(7, 7, 7, 5),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF2D190F), Color(0xFF684027), Color(0xFF2D190F)]),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: antiqueGold, width: 1.4),
            ),
            child: Row(children: [
              roundControl(Icons.home_rounded, () => setState(() { tab = 0; search = ''; }), size: 35),
              const SizedBox(width: 7),
              const Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('OLD STYLE', style: TextStyle(color: Color(0xFFFFD88A), fontFamily: 'Georgia', fontWeight: FontWeight.bold, letterSpacing: 2.2, fontSize: 18, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
                Text('✦  NEW MEMORIES  ✦', style: TextStyle(color: Color(0xFFFFEAC2), fontFamily: 'Georgia', fontWeight: FontWeight.w600, letterSpacing: 2, fontSize: 10)),
              ])),
              roundControl(Icons.star_rounded, () => setState(() { tab = 2; selectedBookIndex = 0; }), size: 35),
              const SizedBox(width: 6),
              roundControl(Icons.settings_rounded, () => setState(() => tab = 4), size: 35),
            ]),
          ),
          // Open book
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(5, 2, 5, 5),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xFF2B190F),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: const Color(0xFFB98B4E), width: 1.4),
              ),
              child: Stack(children: [
                Row(children: [
                  Expanded(
                    child: bookPageSurface(
                      left: true,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 9, 10, 8),
                        child: Column(children: [
                          Text('YOUR MEMORIES', style: TextStyle(color: pageInk, fontWeight: FontWeight.bold, letterSpacing: 1.4, fontSize: compact ? 10 : 12)),
                          const SizedBox(height: 3),
                          Container(height: 1, color: const Color(0xFFC9A46B)),
                          const SizedBox(height: 7),
                          Expanded(
                            child: list.isEmpty
                                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    const Icon(Icons.photo_album_outlined, color: Color(0xFF9B7549), size: 42),
                                    const SizedBox(height: 8),
                                    Text('Your story begins\nwith a photograph', textAlign: TextAlign.center, style: TextStyle(color: pageInk, fontSize: 12, fontStyle: FontStyle.italic)),
                                  ]))
                                : GridView.builder(
                                    physics: const NeverScrollableScrollPhysics(),
                                    padding: EdgeInsets.zero,
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2, crossAxisSpacing: 8, mainAxisSpacing: 9, childAspectRatio: .82,
                                    ),
                                    itemCount: 4,
                                    itemBuilder: (_, slot) {
                                      final index = (selectedBookIndex + slot) % list.length;
                                      return photoFrame(list[index], index);
                                    },
                                  ),
                          ),
                          const SizedBox(height: 3),
                          Text('${list.length} precious moments', style: const TextStyle(color: Color(0xFF987044), fontSize: 9, fontStyle: FontStyle.italic)),
                        ]),
                      ),
                    ),
                  ),
                  // Raised centre spine with stitched details
                  Container(
                    width: 9,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(colors: [Color(0xFF9B7144), Color(0xFF4A2B1B), Color(0xFFB58A50), Color(0xFF4A2B1B)]),
                      boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 4)],
                    ),
                  ),
                  Expanded(
                    child: bookPageSurface(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(9, 9, 8, 8),
                        child: Column(children: [
                          Text('A MOMENT TO KEEP', style: TextStyle(color: pageInk, fontWeight: FontWeight.bold, letterSpacing: 1.3, fontSize: compact ? 10 : 12)),
                          const SizedBox(height: 3),
                          Container(height: 1, color: const Color(0xFFC9A46B)),
                          const SizedBox(height: 8),
                          Expanded(
                            child: current == null
                                ? Center(child: Icon(Icons.photo_camera_outlined, color: const Color(0xFFB99A70), size: 48))
                                : Stack(children: [
                                    Positioned.fill(
                                      child: Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFCF3),
                                          border: Border.all(color: const Color(0xFFB78C4F), width: 2),
                                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(1, 3))],
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.all(3),
                                          decoration: BoxDecoration(border: Border.all(color: const Color(0xFFD8BD8B))),
                                          child: FutureBuilder<File?>(
                                            future: current.file,
                                            builder: (_, snap) => snap.hasData
                                                ? Image.file(snap.data!, fit: BoxFit.contain, width: double.infinity, height: double.infinity)
                                                : const Center(child: CircularProgressIndicator(color: gold)),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Align(alignment: Alignment.centerLeft, child: roundControl(Icons.chevron_left_rounded, () => setState(() => selectedBookIndex = (selectedBookIndex - 1 + list.length) % list.length), size: compact ? 31 : 37)),
                                    Align(alignment: Alignment.centerRight, child: roundControl(Icons.chevron_right_rounded, () => setState(() => selectedBookIndex = (selectedBookIndex + 1) % list.length), size: compact ? 31 : 37)),
                                    Positioned(top: 5, right: 5, child: roundControl(Icons.open_in_full, () => openViewer(current, list), size: 30)),
                                  ]),
                          ),
                          const SizedBox(height: 4),
                          Text(current == null ? 'Every picture tells a story' : '${selectedBookIndex + 1} / ${list.length}', style: const TextStyle(color: Color(0xFF987044), fontSize: 9, fontStyle: FontStyle.italic)),
                        ]),
                      ),
                    ),
                  ),
                ]),
                // Decorative corner flourishes
                const Positioned(left: 3, top: 3, child: Icon(Icons.auto_awesome, size: 13, color: Color(0xFFB78B4E))),
                const Positioned(right: 3, top: 3, child: Icon(Icons.auto_awesome, size: 13, color: Color(0xFFB78B4E))),
              ]),
            ),
          ),
          // Main photo actions
          Padding(
            padding: EdgeInsets.fromLTRB(6, compact ? 1 : 4, 6, 4),
            child: Row(children: [
              _toolTile(Icons.auto_fix_high, 'AI Editor', const Color(0xFF6942A1), () => _message('AI editing is not connected yet.')),
              _toolTile(Icons.palette_outlined, 'Filters', const Color(0xFF376A3C), () => _message('Filters are not connected yet.')),
              _toolTile(Icons.tune_rounded, 'Edit', const Color(0xFF315B83), () => current == null ? null : openViewer(current, list)),
              _toolTile(Icons.save_alt_rounded, 'Save', const Color(0xFF8B5A20), () => _message('The original photo is already in your phone gallery.')),
              _toolTile(Icons.share_rounded, 'Share', const Color(0xFF376A3C), () async {
                if (current != null) {
                  final f = await current.file;
                  if (f != null) await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
                }
              }),
            ]),
          ),
          // AI feature ribbon
          Container(
            margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEBC9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFC99A56)),
            ),
            child: Row(children: [
              _miniTool(Icons.auto_awesome, 'Enhance\nquality', () => _message('AI enhancement is not connected yet.')),
              _miniTool(Icons.history, 'Restore\nold photo', () => _message('Photo restoration is not connected yet.')),
              _miniTool(Icons.wallpaper, 'Change\nbackground', () => _message('Background replacement is not connected yet.')),
              _miniTool(Icons.layers_clear, 'Remove\nbackground', () => _message('Background removal is not connected yet.')),
              _miniTool(Icons.brush, 'Artistic\neffects', () => _message('Artistic effects are not connected yet.')),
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
