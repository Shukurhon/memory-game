import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

class CardItem {
  final int pairId;
  bool isFaceUp;
  bool isMatched;

  CardItem({
    required this.pairId,
    this.isFaceUp = false,
    this.isMatched = false,
  });
}

class GameHistory {
  final int moves;
  final int seconds;
  final DateTime date;

  GameHistory({required this.moves, required this.seconds, required this.date});

  Map<String, dynamic> toJson() => {
    'moves': moves,
    'seconds': seconds,
    'date': date.toIso8601String(),
  };

  factory GameHistory.fromJson(Map<String, dynamic> json) => GameHistory(
    moves: json['moves'],
    seconds: json['seconds'],
    date: DateTime.parse(json['date']),
  );
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  final List<String> _allEmoji = const [
    "🍎",
    "🐶",
    "⚽",
    "🚗",
    "🎧",
    "🌟",
    "🍕",
    "🐼",
    "🎮",
    "🎨",
    "🎭",
    "🎪",
    "🎯",
    "🎲",
    "🎸",
    "🎹",
    "🏀",
    "🏈",
    "⚾",
    "🎾",
    "🏐",
    "🏉",
    "🎱",
    "🏓",
    "🍔",
    "🍟",
    "🌭",
    "🍿",
    "🧁",
    "🍰",
    "🎂",
    "🍩",
    "🐱",
    "🐭",
    "🐹",
    "🐰",
    "🦊",
    "🐻",
    "🐨",
    "🐯",
    "🌺",
    "🌸",
    "🌼",
    "🌻",
    "🌷",
    "🌹",
    "💐",
    "🌴",
    "⭐",
    "✨",
    "💫",
    "🌙",
    "☀️",
    "⚡",
    "🔥",
    "💧",
    "🎈",
    "🎁",
    "🎀",
    "🎊",
    "🎉",
    "🏆",
    "🥇",
    "🎖️",
  ];

  late List<String> _emoji;

  late List<CardItem> _cards;
  int? _firstIndex;
  int? _secondIndex;
  bool _busy = false;
  int _moves = 0;
  int _matchedPairs = 0;
  int _seconds = 0;
  Timer? _timer;
  bool _gameStarted = false;
  List<GameHistory> _history = [];

  late AnimationController _winController;
  late Animation<double> _winScaleAnimation;

  BannerAd? _bannerAd;
  InterstitialAd? _interstitialAd;
  bool _isBannerLoaded = false;

  bool _isLoading = false;
  bool _hasNetworkError = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  @override
  void initState() {
    super.initState();

    // Har safar o'yin boshlanganda tasodifiy emojilar tanlaymiz
    _selectRandomEmojis();

    _winController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _winScaleAnimation = CurvedAnimation(
      parent: _winController,
      curve: Curves.elasticOut,
    );

    _setupConnectivityListener();

    // Reklamalarni darhol yuklaymiz
    _loadBannerAd();
    _loadInterstitialAd();

    _loadHistory();
    _newGame();
  }

  void _selectRandomEmojis() {
    final shuffled = List<String>.from(_allEmoji)..shuffle();
    _emoji = shuffled.take(8).toList();
  }

  void _setupConnectivityListener() {
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      List<ConnectivityResult> results,
    ) {
      if (!mounted) return;

      if (results.isEmpty || results.first == ConnectivityResult.none) {
        setState(() {
          _isLoading = true;
          _hasNetworkError = true;
        });
        _stopTimer();
      } else {
        setState(() {
          _isLoading = false;
          _hasNetworkError = false;
        });
        if (_gameStarted && (_timer == null || !_timer!.isActive)) {
          _startTimer();
        }
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _winController.dispose();
    _bannerAd?.dispose();
    _interstitialAd?.dispose();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  void _loadBannerAd() {
    _bannerAd = BannerAd(
      adUnitId: 'ca-app-pub-5330822727049634/1507579160',
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          debugPrint('Banner ad loaded');
          if (mounted) setState(() => _isBannerLoaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('Banner ad failed: $error');
          ad.dispose();
          if (mounted) setState(() => _isBannerLoaded = false);
        },
      ),
    )..load();
  }

  void _loadInterstitialAd() {
    InterstitialAd.load(
      adUnitId: 'ca-app-pub-5330822727049634/7056237559',
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          debugPrint('Interstitial ad loaded');
          if (mounted) {
            setState(() => _interstitialAd = ad);
          }
        },
        onAdFailedToLoad: (error) {
          debugPrint('Interstitial ad failed: $error');
          if (mounted) {
            setState(() => _interstitialAd = null);
          }
          // Qayta urinib ko'ramiz
          Future.delayed(const Duration(seconds: 5), () {
            if (mounted) _loadInterstitialAd();
          });
        },
      ),
    );
  }

  void _showInterstitialAd() {
    if (_interstitialAd != null) {
      _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          debugPrint('Interstitial ad dismissed');
          ad.dispose();
          _loadInterstitialAd(); // Keyingi uchun yuklaymiz
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          debugPrint('Interstitial ad show failed: $error');
          ad.dispose();
          _loadInterstitialAd();
        },
      );
      _interstitialAd!.show();
      _interstitialAd = null;
    } else {
      debugPrint('Interstitial ad not ready');
    }
  }

  Future<void> _loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final historyJson = prefs.getStringList('game_history') ?? [];

      final List<GameHistory> loadedHistory = [];
      for (final jsonStr in historyJson) {
        final json = jsonDecode(jsonStr);
        loadedHistory.add(GameHistory.fromJson(json));
      }

      loadedHistory.sort((a, b) => b.date.compareTo(a.date));
      if (mounted) {
        setState(() => _history = loadedHistory.take(10).toList());
      }
    } catch (e) {
      debugPrint('Error loading history: $e');
    }
  }

  Future<void> _saveHistory() async {
    try {
      final newHistory = GameHistory(
        moves: _moves,
        seconds: _seconds,
        date: DateTime.now(),
      );

      _history.insert(0, newHistory);
      if (_history.length > 10) _history = _history.take(10).toList();

      final prefs = await SharedPreferences.getInstance();
      final historyJson = _history.map((h) => jsonEncode(h.toJson())).toList();
      await prefs.setStringList('game_history', historyJson);

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Error saving history: $e');
    }
  }

  void _startTimer() {
    if (_gameStarted) return;
    _gameStarted = true;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() => _seconds++);
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _gameStarted = false;
  }

  String _formatTime(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  void _newGame() {
    _stopTimer();

    // Har safar yangi o'yinda yangi emojilar tanlaymiz
    _selectRandomEmojis();

    final pairsCount = 8;
    final ids = List<int>.generate(pairsCount, (i) => i);
    final list = <CardItem>[];

    for (final id in ids) {
      list.add(CardItem(pairId: id));
      list.add(CardItem(pairId: id));
    }
    list.shuffle(Random());

    if (mounted) {
      setState(() {
        _cards = list;
        _firstIndex = null;
        _secondIndex = null;
        _busy = false;
        _moves = 0;
        _matchedPairs = 0;
        _seconds = 0;
        _gameStarted = false;
      });
    }
  }

  Future<void> _onTapCard(int index) async {
    if (_busy || _hasNetworkError) return;

    final card = _cards[index];
    if (card.isMatched || card.isFaceUp) return;

    if (!_gameStarted && _firstIndex == null) {
      _startTimer();
    }

    setState(() => card.isFaceUp = true);

    if (_firstIndex == null) {
      _firstIndex = index;
      return;
    }

    _secondIndex = index;
    _moves += 1;

    final first = _cards[_firstIndex!];
    final second = _cards[_secondIndex!];

    _busy = true;

    if (first.pairId == second.pairId) {
      await Future.delayed(const Duration(milliseconds: 400));
      if (mounted) {
        setState(() {
          first.isMatched = true;
          second.isMatched = true;
          _matchedPairs += 1;
        });
      }

      _resetPick();

      if (_matchedPairs == _emoji.length) {
        _stopTimer();
        await _saveHistory();
        _winController.forward(from: 0);
        await Future.delayed(const Duration(milliseconds: 300));
        _showWinDialog();
      }
      _busy = false;
      return;
    } else {
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) {
        setState(() {
          first.isFaceUp = false;
          second.isFaceUp = false;
        });
      }
      _resetPick();
      _busy = false;
    }
  }

  void _resetPick() {
    _firstIndex = null;
    _secondIndex = null;
  }

  void _showWinDialog() {
    _busy = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ScaleTransition(
        scale: _winScaleAnimation,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("🎉 "),
              Flexible(
                child: Text(
                  "Congratulations!",
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Text(" 🎉"),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("All pairs found!", style: TextStyle(fontSize: 16)),
              const SizedBox(height: 20),
              _buildStatRow(Icons.timer, "Time", _formatTime(_seconds)),
              const SizedBox(height: 12),
              _buildStatRow(Icons.touch_app, "Moves", "$_moves"),
              const SizedBox(height: 12),
              _buildStatRow(
                Icons.speed,
                "Average",
                "${(_seconds / _moves).toStringAsFixed(1)}s/move",
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                // Reklamani ko'rsatamiz va keyin yangi o'yin boshlaymiz
                _showInterstitialAd();
                // Reklama yopilgandan so'ng yangi o'yin avtomatik boshlanadi
                Future.delayed(const Duration(milliseconds: 500), _newGame);
              },
              icon: const Icon(Icons.refresh),
              label: const Text("New Game"),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    ).then((_) => _busy = false);
  }

  void _showHistoryDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Icon(Icons.history, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Text("Game History"),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: _history.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: Text(
                      "No history yet\nStart your first game!",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15),
                    ),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: _history.length,
                  itemBuilder: (context, i) {
                    final h = _history[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primaryContainer,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(
                          '${_formatTime(h.seconds)} • ${h.moves} moves',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${h.date.day}.${h.date.month}.${h.date.year} ${h.date.hour}:${h.date.minute.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close"),
          ),
        ],
      ),
    );
  }

  Widget _buildStatRow(IconData icon, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 15)),
          ],
        ),
        Text(
          value,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isSmall = size.width < 360;
    final isMedium = size.width >= 360 && size.width < 600;

    int crossAxisCount;
    double cardSpacing;
    double horizontalPadding;

    if (isSmall) {
      crossAxisCount = 4;
      cardSpacing = 6;
      horizontalPadding = 8;
    } else if (isMedium) {
      crossAxisCount = 4;
      cardSpacing = 10;
      horizontalPadding = 16;
    } else {
      crossAxisCount = size.width > 800 ? 6 : 4;
      cardSpacing = 12;
      horizontalPadding = 24;
    }

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        title: const Text(
          "Memory Match",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: "History",
            onPressed: _showHistoryDialog,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: "Restart",
            onPressed: () {
              _showInterstitialAd();
              Future.delayed(const Duration(milliseconds: 500), _newGame);
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Stats container
              Container(
                margin: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: 12,
                ),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Theme.of(context).colorScheme.primaryContainer,
                      Theme.of(context).colorScheme.secondaryContainer,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.15),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 400) {
                      return Column(
                        children: [
                          _buildStatsRow(),
                          const SizedBox(height: 12),
                          _buildTimerRow(),
                        ],
                      );
                    } else {
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: _buildStatsRow()),
                          const SizedBox(width: 16),
                          _buildTimerRow(),
                        ],
                      );
                    }
                  },
                ),
              ),

              // Game grid
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxWidth = min(constraints.maxWidth, 600.0);

                      return Center(
                        child: SizedBox(
                          width: maxWidth,
                          child: GridView.builder(
                            physics: const BouncingScrollPhysics(),
                            itemCount: _cards.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: cardSpacing,
                                  mainAxisSpacing: cardSpacing,
                                  childAspectRatio: 1,
                                ),
                            itemBuilder: (context, i) {
                              final c = _cards[i];
                              return _MemoryTile(
                                faceText: _emoji[c.pairId],
                                isFaceUp: c.isFaceUp,
                                isMatched: c.isMatched,
                                onTap: () => _onTapCard(i),
                                index: i,
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Banner Ad - Alohida dizayn bilan
              if (_isBannerLoaded && _bannerAd != null)
                Container(
                  margin: EdgeInsets.only(
                    left: horizontalPadding,
                    right: horizontalPadding,
                    bottom: 12,
                    top: 8,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).colorScheme.surfaceVariant,
                        Theme.of(context).colorScheme.surface,
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Theme.of(
                        context,
                      ).colorScheme.outline.withOpacity(0.2),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Theme.of(
                          context,
                        ).colorScheme.shadow.withOpacity(0.1),
                        blurRadius: 8,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      alignment: Alignment.center,
                      width: _bannerAd!.size.width.toDouble(),
                      height: _bannerAd!.size.height.toDouble(),
                      child: AdWidget(ad: _bannerAd!),
                    ),
                  ),
                )
              else
                const SizedBox(height: 12),
            ],
          ),

          // Loading overlay
          if (_isLoading || _hasNetworkError)
            Container(
              color: Colors.black.withOpacity(0.7),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 20,
                        spreadRadius: 5,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _hasNetworkError
                            ? Icons.wifi_off_rounded
                            : Icons.hourglass_empty_rounded,
                        size: 64,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _hasNetworkError
                            ? 'No Internet Connection'
                            : 'Loading...',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _hasNetworkError
                            ? 'Please check your network'
                            : 'Please wait',
                        style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (!_hasNetworkError) ...[
                        const SizedBox(height: 24),
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _buildStatItem(Icons.touch_app_rounded, "Moves", "$_moves"),
        Container(
          width: 1,
          height: 30,
          color: Theme.of(context).colorScheme.outline.withOpacity(0.3),
        ),
        _buildStatItem(
          Icons.check_circle_outline_rounded,
          "Found",
          "$_matchedPairs / ${_cards.length ~/ 2}",
        ),
      ],
    );
  }

  Widget _buildTimerRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.timer_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Text(
            _formatTime(_seconds),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(IconData icon, String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 24, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _MemoryTile extends StatefulWidget {
  final String faceText;
  final bool isFaceUp;
  final bool isMatched;
  final VoidCallback onTap;
  final int index;

  const _MemoryTile({
    required this.faceText,
    required this.isFaceUp,
    required this.isMatched,
    required this.onTap,
    required this.index,
  });

  @override
  State<_MemoryTile> createState() => _MemoryTileState();
}

class _MemoryTileState extends State<_MemoryTile>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _flipAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    _flipAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0,
          end: 1.1,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 50,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.1,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 50,
      ),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_MemoryTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isFaceUp != oldWidget.isFaceUp ||
        widget.isMatched != oldWidget.isMatched) {
      if (widget.isFaceUp || widget.isMatched) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final angle = _flipAnimation.value * pi;
        final isFront = angle > pi / 2;

        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.001)
            ..rotateY(angle),
          child: ScaleTransition(
            scale: _scaleAnimation,
            child: GestureDetector(
              onTap: widget.isMatched ? null : widget.onTap,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: widget.isMatched
                      ? LinearGradient(
                          colors: [
                            cs.tertiary.withOpacity(0.6),
                            cs.tertiaryContainer.withOpacity(0.8),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : LinearGradient(
                          colors: isFront
                              ? [cs.surface, cs.surfaceVariant]
                              : [cs.primary, cs.primary.withOpacity(0.8)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                  border: Border.all(
                    color: widget.isMatched
                        ? cs.tertiary.withOpacity(0.5)
                        : (isFront
                              ? cs.outlineVariant.withOpacity(0.5)
                              : Colors.transparent),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (widget.isMatched ? cs.tertiary : cs.primary)
                          .withOpacity(0.2),
                      blurRadius: widget.isMatched ? 16 : 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Center(
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(isFront ? 0 : pi),
                    child: isFront
                        ? Text(
                            widget.faceText,
                            style: TextStyle(
                              fontSize: MediaQuery.of(context).size.width < 360
                                  ? 28
                                  : 36,
                            ),
                          )
                        : Icon(
                            Icons.auto_awesome_rounded,
                            color: cs.onPrimary,
                            size: MediaQuery.of(context).size.width < 360
                                ? 28
                                : 36,
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
