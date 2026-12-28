
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OldMemoriesApp());
}

const Color cream = Color(0xFFF5EFE3);
const Color paper = Color(0xFFFFFCF5);
const Color brown = Color(0xFF684B35);
const Color gold = Color(0xFFB18A56);
const Color ink = Color(0xFF30271F);

class OldMemoriesApp extends StatelessWidget {
  const OldMemoriesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'OLD STYLE NEW MEMORIES',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: cream,
        colorScheme: ColorScheme.fromSeed(
          seedColor: brown,
          surface: paper,
        ),
        fontFamily: 'Georgia',
      ),
      home: const GalleryHome(),
    );
  }
}

class GalleryHome extends StatefulWidget {
  const GalleryHome({super.key});

  @override
  State<GalleryHome> createState() => _GalleryHomeState();
}

class _GalleryHomeState extends State<GalleryHome> {
  List<AssetEntity> photos = [];
  bool loading = true;
  bool permissionDenied = false;
  String albumName = 'ALL MEMORIES';
  int tab = 0;

  @override
  void initState() {
    super.initState();
    loadPhotos();
  }

  Future<void> loadPhotos() async {
    setState(() {
      loading = true;
      permissionDenied = false;
    });

    try {
      final permission =
          await PhotoManager.requestPermissionExtend();

      if (!permission.hasAccess) {
        if (mounted) {
          setState(() {
            loading = false;
            permissionDenied = true;
          });
        }
        return;
      }

      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: true,
      );

      if (albums.isEmpty) {
        if (mounted) {
          setState(() {
            photos = [];
            loading = false;
          });
        }
        return;
      }

      final images = await albums.first.getAssetListPaged(
        page: 0,
        size: 300,
      );

      if (mounted) {
        setState(() {
          photos = images;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  void openPhoto(int index) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoViewer(
          photos: photos,
          initialIndex: index,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.camera_alt_outlined,
                        color: brown,
                        size: 27,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'OLD STYLE',
                          style: TextStyle(
                            color: brown,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 3,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: loadPhotos,
                        icon: const Icon(
                          Icons.refresh,
                          color: brown,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'NEW MEMORIES',
                    style: TextStyle(
                      color: gold,
                      fontSize: 15,
                      letterSpacing: 5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    height: 1,
                    color: gold.withOpacity(0.5),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Every picture tells a story.',
                    style: TextStyle(
                      color: ink,
                      fontSize: 22,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '${photos.length} precious memories',
                    style: const TextStyle(
                      color: brown,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: brown,
                      ),
                    )
                  : permissionDenied
                      ? _permissionScreen()
                      : photos.isEmpty
                          ? _emptyScreen()
                          : RefreshIndicator(
                              color: brown,
                              onRefresh: loadPhotos,
                              child: GridView.builder(
                                padding: const EdgeInsets.all(12),
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 9,
                                  mainAxisSpacing: 9,
                                ),
                                itemCount: photos.length,
                                itemBuilder: (context, index) {
                                  return PhotoTile(
                                    asset: photos[index],
                                    onTap: () => openPhoto(index),
                                  );
                                },
                              ),
                            ),
            ),

            Container(
              decoration: BoxDecoration(
                color: paper,
                border: Border(
                  top: BorderSide(
                    color: gold.withOpacity(0.35),
                  ),
                ),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: const Center(
                child: Text(
                  'PRESERVE THE MOMENT • KEEP THE MEMORY',
                  style: TextStyle(
                    color: brown,
                    fontSize: 10,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _permissionScreen() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(25),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.photo_library_outlined,
              color: gold,
              size: 65,
            ),
            const SizedBox(height: 20),
            const Text(
              'YOUR MEMORIES ARE WAITING',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: brown,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Allow photo access to display your gallery.',
              textAlign: TextAlign.center,
              style: TextStyle(color: ink),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () async {
                await PhotoManager.openSetting();
                await loadPhotos();
              },
              child: const Text('OPEN SETTINGS'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyScreen() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(
            Icons.photo_album_outlined,
            color: gold,
            size: 65,
          ),
          SizedBox(height: 15),
          Text(
            'NO MEMORIES YET',
            style: TextStyle(
              color: brown,
              fontSize: 18,
              letterSpacing: 2,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Your pictures will appear here.',
            style: TextStyle(color: ink),
          ),
        ],
      ),
    );
  }
}

class PhotoTile extends StatelessWidget {
  final AssetEntity asset;
  final VoidCallback onTap;

  const PhotoTile({
    super.key,
    required this.asset,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: paper,
          border: Border.all(
            color: gold.withOpacity(0.5),
          ),
        ),
        child: ClipRRect(
          child: AssetThumbnail(asset: asset),
        ),
      ),
    );
  }
}

class AssetThumbnail extends StatelessWidget {
  final AssetEntity asset;

  const AssetThumbnail({
    super.key,
    required this.asset,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: asset.thumbnailDataWithSize(
        const ThumbnailSize(400, 400),
      ),
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          );
        }

        return Container(
          color: const Color(0xFFE8DDCA),
          child: const Icon(
            Icons.image_outlined,
            color: brown,
          ),
        );
      },
    );
  }
}

class PhotoViewer extends StatefulWidget {
  final List<AssetEntity> photos;
  final int initialIndex;

  const PhotoViewer({
    super.key,
    required this.photos,
    required this.initialIndex,
  });

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late PageController controller;
  late int currentIndex;

  @override
  void initState() {
    super.initState();
    currentIndex = widget.initialIndex;
    controller = PageController(initialPage: currentIndex);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF211B16),
      appBar: AppBar(
        backgroundColor: const Color(0xFF211B16),
        foregroundColor: cream,
        title: Text(
          '${currentIndex + 1} / ${widget.photos.length}',
          style: const TextStyle(
            fontSize: 15,
            letterSpacing: 2,
          ),
        ),
      ),
      body: PageView.builder(
        controller: controller,
        itemCount: widget.photos.length,
        onPageChanged: (index) {
          setState(() {
            currentIndex = index;
          });
        },
        itemBuilder: (context, index) {
          return PhotoFullScreen(
            asset: widget.photos[index],
          );
        },
      ),
    );
  }
}

class PhotoFullScreen extends StatelessWidget {
  final AssetEntity asset;

  const PhotoFullScreen({
    super.key,
    required this.asset,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: asset.file,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(
              color: gold,
            ),
          );
        }

        final file = snapshot.data;

        if (file == null) {
          return const Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: cream,
              size: 50,
            ),
          );
        }

        return Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5,
            child: Image.file(
              file,
              fit: BoxFit.contain,
              width: double.infinity,
            ),
          ),
        );
      },
    );
  }
}
