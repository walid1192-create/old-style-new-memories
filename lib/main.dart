import 'dart:async';
import 'dart:convert';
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
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: page,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: gold, width: 1.4),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 5))],
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 12, 8),
          child: Row(children: [
            const Icon(Icons.auto_stories, color: gold, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('OLD STYLE', style: TextStyle(color: textColor, fontSize: 19, fontWeight: FontWeight.bold, letterSpacing: 2.5)),
              const Text('NEW MEMORIES', style: TextStyle(color: gold, fontSize: 13, letterSpacing: 3.5, fontWeight: FontWeight.bold)),
            ])),
            IconButton(onPressed: loadPhotos, icon: Icon(Icons.refresh, color: textColor)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Divider(color: gold.withOpacity(.7), thickness: 1),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 5, 18, 10),
          child: Row(children: [
            Expanded(child: Text(
              tab == 2 ? 'Treasured Favorites' : 'Every picture tells a story.',
              style: TextStyle(color: textColor, fontSize: 18, fontStyle: FontStyle.italic),
            )),
            Text('${list.length} photos', style: const TextStyle(color: gold, fontSize: 12)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            onChanged: (v) => setState(() => search = v),
            style: TextStyle(color: textColor),
            decoration: InputDecoration(
              hintText: 'Search your memories...',
              prefixIcon: const Icon(Icons.search, color: gold),
              filled: true,
              fillColor: dark ? leather : parchment,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        if (selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(children: [
              Text('${selected.length} selected', style: TextStyle(color: textColor)),
              const Spacer(),
              IconButton(onPressed: shareSelected, icon: const Icon(Icons.share, color: gold)),
              IconButton(onPressed: deleteSelected, icon: const Icon(Icons.delete_outline, color: Colors.red)),
              TextButton(onPressed: () => setState(() => selected.clear()), child: const Text('Cancel')),
            ]),
          ),
        Expanded(
          child: list.isEmpty
            ? Center(child: Text('No memories found yet.', style: TextStyle(color: textColor)))
            : GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3, crossAxisSpacing: 9, mainAxisSpacing: 10,
                ),
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final asset = list[index];
                  return GestureDetector(
                    onTap: () {
                      if (selected.isNotEmpty) {
                        setState(() => selected.contains(asset.id) ? selected.remove(asset.id) : selected.add(asset.id));
                      } else {
                        openViewer(asset, list);
                      }
                    },
                    onLongPress: () => setState(() => selected.add(asset.id)),
                    child: Stack(fit: StackFit.expand, children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: parchment, border: Border.all(color: gold, width: 1)),
                        child: ClipRRect(borderRadius: BorderRadius.circular(3), child: AssetThumb(asset: asset)),
                      ),
                      Positioned(
                        top: 4, right: 4,
                        child: GestureDetector(
                          onTap: () => toggleFavorite(asset),
                          child: Icon(
                            favorites.contains(asset.id) ? Icons.favorite : Icons.favorite_border,
                            color: favorites.contains(asset.id) ? Colors.red : Colors.white,
                            shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
                            size: 21,
                          ),
                        ),
                      ),
                      if (selected.contains(asset.id))
                        Container(color: gold.withOpacity(.35), child: const Icon(Icons.check_circle, color: Colors.white, size: 32)),
                    ]),
                  );
                },
              ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text('PRESERVE THE MOMENT  •  KEEP THE MEMORY',
            style: TextStyle(color: dark ? parchment : leather, fontSize: 9, letterSpacing: 1.2)),
        ),
      ]),
    );
  }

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
    final chosen = <String>{};
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Choose memories'),
        content: SizedBox(width: double.maxFinite, height: 360, child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 5, mainAxisSpacing: 5),
          itemCount: widget.allPhotos.length,
          itemBuilder: (_, i) {
            final p = widget.allPhotos[i];
            final checked = ids.contains(p.id) || chosen.contains(p.id);
            return GestureDetector(
              onTap: () => refresh(() { if (chosen.contains(p.id)) { chosen.remove(p.id); } else { chosen.add(p.id); } }),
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
    if (chosen.isNotEmpty) {
      setState(() => ids.addAll(chosen));
      await widget.onChanged(MemoryAlbum(widget.album.id, widget.album.name, ids.toList()));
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

  const PhotoBookViewer({
    super.key,
    required this.photos,
    required this.initialIndex,
    required this.favoriteIds,
    required this.onFavorite,
  });

  @override
  State<PhotoBookViewer> createState() => _PhotoBookViewerState();
}

class _PhotoBookViewerState extends State<PhotoBookViewer> {
  late int index;
  late final TransformationController _zoomController;
  Timer? timer;
  bool playing = false;

  static const int _pagePhotoCount = 4;

  int get _pageStart => (index ~/ _pagePhotoCount) * _pagePhotoCount;

  @override
  void initState() {
    super.initState();
    index = widget.initialIndex.clamp(0, widget.photos.length - 1).toInt();
    _zoomController = TransformationController();
  }

  @override
  void dispose() {
    timer?.cancel();
    _zoomController.dispose();
    super.dispose();
  }

  void _selectPhoto(int newIndex) {
    if (newIndex < 0 || newIndex >= widget.photos.length) return;
    setState(() {
      index = newIndex;
      _zoomController.value = Matrix4.identity();
    });
  }

  void _toggleZoom() {
    final isZoomed = _zoomController.value.getMaxScaleOnAxis() > 1.05;
    setState(() {
      _zoomController.value = isZoomed
          ? Matrix4.identity()
          : (Matrix4.identity()
            ..translate(-MediaQuery.of(context).size.width * 0.18,
                -MediaQuery.of(context).size.height * 0.12)
            ..scale(2.0));
    });
  }

  void slideshow() {
    if (playing) {
      timer?.cancel();
      setState(() => playing = false);
    } else {
      setState(() => playing = true);
      timer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!mounted || widget.photos.isEmpty) return;
        final next = (index + 1) % widget.photos.length;
        _selectPhoto(next);
      });
    }
  }

  Widget _pageDecoration({required Widget child, required bool left}) {
    return Container(
      margin: const EdgeInsets.all(3),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: gold, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(1, 2)),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFD8BD8B), width: 1),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(5),
            child: child,
          ),
          Positioned(
            bottom: 1,
            left: left ? 4 : null,
            right: left ? null : 4,
            child: Icon(
              left ? Icons.auto_awesome : Icons.star_border,
              size: 13,
              color: gold.withOpacity(.75),
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbnail(AssetEntity photo, int photoIndex) {
    final selected = photoIndex == index;
    return GestureDetector(
      onTap: () => _selectPhoto(photoIndex),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.all(selected ? 4 : 2),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFE3A0) : const Color(0xFFE8D8B9),
          border: Border.all(
            color: selected ? gold : const Color(0xFFC7AD7D),
            width: selected ? 2.2 : 1,
          ),
          boxShadow: selected
              ? const [BoxShadow(color: Colors.black26, blurRadius: 5)]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: AssetThumb(asset: photo),
        ),
      ),
    );
  }

  Widget _leftPage() {
    final end = (_pageStart + _pagePhotoCount).clamp(0, widget.photos.length).toInt();
    final pagePhotos = widget.photos.sublist(_pageStart, end);

    return _pageDecoration(
      left: true,
      child: Column(
        children: [
          const Text(
            'OUR MEMORIES',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF79552F),
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: pagePhotos.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 7,
                mainAxisSpacing: 7,
              ),
              itemBuilder: (_, i) =>
                  _thumbnail(pagePhotos[i], _pageStart + i),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _pageStart > 0
                    ? () => _selectPhoto(_pageStart - 1)
                    : null,
                icon: const Icon(Icons.chevron_left, color: leather),
              ),
              Text(
                '${_pageStart + 1}–$end / ${widget.photos.length}',
                style: const TextStyle(color: leather, fontSize: 9),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: end < widget.photos.length
                    ? () => _selectPhoto(end)
                    : null,
                icon: const Icon(Icons.chevron_right, color: leather),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rightPage() {
    final asset = widget.photos[index];
    return _pageDecoration(
      left: false,
      child: Column(
        children: [
          const Text(
            'A SPECIAL MOMENT',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF79552F),
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.3,
            ),
          ),
          const SizedBox(height: 7),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xFFE9D9B9),
                border: Border.all(color: const Color(0xFFC5A36C), width: 1.5),
              ),
              child: ClipRect(
                child: FutureBuilder(
                  future: asset.file,
                  builder: (_, snap) {
                    if (!snap.hasData) {
                      return const Center(
                        child: CircularProgressIndicator(color: gold),
                      );
                    }
                    return GestureDetector(
                      onDoubleTap: _toggleZoom,
                      child: InteractiveViewer(
                        transformationController: _zoomController,
                        minScale: 1,
                        maxScale: 5,
                        boundaryMargin: const EdgeInsets.all(24),
                        clipBehavior: Clip.hardEdge,
                        child: Image.file(
                          snap.data!,
                          fit: BoxFit.contain,
                          width: double.infinity,
                          height: double.infinity,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            asset.createDateTime.toLocal().toString().split('.').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF79552F),
              fontSize: 9,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.photos.isEmpty) {
      return const Scaffold(
        backgroundColor: leatherDark,
        body: Center(
          child: Text('No photos', style: TextStyle(color: paper)),
        ),
      );
    }

    final asset = widget.photos[index];
    return Scaffold(
      backgroundColor: leatherDark,
      appBar: AppBar(
        backgroundColor: leatherDark,
        foregroundColor: paper,
        title: const Text(
          'OLD STYLE NEW MEMORIES',
          style: TextStyle(fontSize: 14, letterSpacing: 1),
        ),
        actions: [
          IconButton(
            tooltip: playing ? 'Pause slideshow' : 'Slideshow',
            onPressed: slideshow,
            icon: Icon(playing ? Icons.pause : Icons.slideshow),
          ),
          IconButton(
            tooltip: 'Favorite',
            onPressed: () => widget.onFavorite(asset),
            icon: Icon(
              widget.favoriteIds.contains(asset.id)
                  ? Icons.favorite
                  : Icons.favorite_border,
              color: Colors.redAccent,
            ),
          ),
          IconButton(
            tooltip: 'Share',
            onPressed: () async {
              final file = await asset.file;
              if (file != null) {
                await SharePlus.instance.share(
                  ShareParams(files: [XFile(file.path)]),
                );
              }
            },
            icon: const Icon(Icons.share),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Container(
                margin: const EdgeInsets.fromLTRB(7, 5, 7, 4),
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: const Color(0xFF4A2B19),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: gold, width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black45,
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(flex: 44, child: _leftPage()),
                    Container(
                      width: 5,
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF9B7546),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    Expanded(flex: 56, child: _rightPage()),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 9),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _toggleZoom,
                      icon: const Icon(Icons.zoom_in),
                      label: const Text('Zoom'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: parchment,
                        side: const BorderSide(color: gold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _zoomController.value = Matrix4.identity(),
                      icon: const Icon(Icons.fit_screen),
                      label: const Text('Fit'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: parchment,
                        side: const BorderSide(color: gold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final file = await asset.file;
                        if (file != null) {
                          await SharePlus.instance.share(
                            ShareParams(files: [XFile(file.path)]),
                          );
                        }
                      },
                      icon: const Icon(Icons.share),
                      label: const Text('Share'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: parchment,
                        side: const BorderSide(color: gold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 5),
              child: Text(
                'Pinch with two fingers • Double tap to zoom',
                style: TextStyle(color: parchment, fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
