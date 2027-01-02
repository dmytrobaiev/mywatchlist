import 'dart:async';
import 'package:flutter/material.dart';
import 'package:animated_text_kit/animated_text_kit.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/settings/language_settings.dart';
import 'package:mywatchlist/screens/onboarding_trackers.dart';
import 'package:mywatchlist/screens/settings/theme_settings.dart';

/// First-launch setup: a welcome page, then trackers, language and theme.
class IntroScreen extends StatefulWidget {
  final VoidCallback? onDone;
  const IntroScreen({this.onDone, super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

/// Which container colour a feature card is painted with.
enum _FeatureTone { primary, secondary, tertiary }

typedef _Feature = ({
  IconData icon,
  String title,
  String description,
  _FeatureTone tone,
});

class _IntroScreenState extends State<IntroScreen> with TickerProviderStateMixin {
  static const int pageLength = 4;
  int pageIndex = 0;
  late PageController pageController;
  late PageController featurePageController;
  int currentFeatureIndex = 0;
  Timer? _featureTimer;
  late AnimationController _logoAnimationController;
  late Animation<double> _logoRotateAnimation;
  late Animation<double> _logoScaleAnimation;

  /// Read at each build, so a language picked on a later page applies here too.
  List<_Feature> get features => [
        (
          icon: Icons.playlist_add_check_rounded,
          title: S.current.Intro_Track_Title,
          description: S.current.Intro_Track_Description,
          tone: _FeatureTone.primary,
        ),
        (
          icon: Icons.explore_rounded,
          title: S.current.Intro_Discover_Title,
          description: S.current.Intro_Discover_Description,
          tone: _FeatureTone.secondary,
        ),
        (
          icon: Icons.sync_rounded,
          title: S.current.Intro_Sync_Title,
          description: S.current.Intro_Sync_Description,
          tone: _FeatureTone.tertiary,
        ),
      ];

  @override
  void initState() {
    super.initState();
    pageController = PageController();
    featurePageController = PageController();

    _logoAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _logoRotateAnimation = Tween<double>(begin: -0.05, end: 0.05).animate(
      CurvedAnimation(
        parent: _logoAnimationController,
        curve: Curves.easeInOut,
      ),
    );

    _logoScaleAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(
        parent: _logoAnimationController,
        curve: Curves.easeInOut,
      ),
    );

    _featureTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (pageIndex == 0 && mounted) {
        final nextIndex = (currentFeatureIndex + 1) % features.length;
        setState(() {
          currentFeatureIndex = nextIndex;
        });
        featurePageController.animateToPage(
          nextIndex,
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  void changePage(int index) {
    pageController.animateToPage(index,
        duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    if (mounted) {
      setState(() {
        pageIndex = index;
      });
    }
  }

  @override
  void dispose() {
    pageController.dispose();
    featurePageController.dispose();
    _featureTimer?.cancel();
    _logoAnimationController.dispose();
    super.dispose();
  }

  bool get _showPageNavigator => !lastPage;
  bool get lastPage => pageIndex == (pageLength - 1);
  bool get isLoginPage => pageIndex == 1;
  String get _nextButtonText => isLoginPage ? S.current.Skip : S.current.Next;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          PageView(
            controller: pageController,
            onPageChanged: (value) {
              if (mounted) {
                setState(() {
                  pageIndex = value;
                });
              }
            },
            children: [
              _welcomePage(),
              const OnboardingTrackers(),
              const LanguageSettings(isIntroPage: true),
              ThemeSettings(isIntroPage: true, onDone: widget.onDone)
            ],
          ),
          if (_showPageNavigator) _pageNavigator(),
        ],
      ),
    );
  }

  Widget _welcomePage() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.primaryContainer.withValues(alpha: 0.3),
            colorScheme.surface,
            colorScheme.secondaryContainer.withValues(alpha: 0.2),
          ],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
          child: Column(
            children: [
              const Spacer(flex: 1),

              AnimatedBuilder(
                animation: _logoAnimationController,
                builder: (context, child) {
                  return Transform.rotate(
                    angle: _logoRotateAnimation.value,
                    child: Transform.scale(
                      scale: _logoScaleAnimation.value,
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colorScheme.primaryContainer,
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.primary.withValues(alpha: 0.3),
                              blurRadius: 40,
                              spreadRadius: 5,
                            ),
                          ],
                        ),
                        child: const CircleAvatar(
                          backgroundImage:
                              AssetImage('assets/images/mwl-black-bg.png'),
                          radius: 56.0,
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 32),

              Column(
                children: [
                  Text(
                    "MyWatchList",
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 60,
                    child: DefaultTextStyle(
                      style: theme.textTheme.titleMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ) ??
                          const TextStyle(),
                      child: AnimatedTextKit(
                        animatedTexts: [
                          TypewriterAnimatedText(
                            S.current.Intro_Tagline,
                            speed: const Duration(milliseconds: 80),
                          ),
                          TypewriterAnimatedText(
                            S.current.Intro_Motto,
                            speed: const Duration(milliseconds: 100),
                          ),
                        ],
                        repeatForever: true,
                        pause: const Duration(milliseconds: 2000),
                      ),
                    ),
                  ),
                ],
              ),

              const Spacer(flex: 1),

              SizedBox(
                height: 220,
                child: Column(
                  children: [
                    Expanded(
                      child: PageView.builder(
                        controller: featurePageController,
                        onPageChanged: (index) {
                          setState(() {
                            currentFeatureIndex = index;
                          });
                        },
                        itemCount: features.length,
                        itemBuilder: (context, index) {
                          return _buildFeatureCard(features[index]);
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(
                        features.length,
                        (index) => AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          height: 8,
                          width: currentFeatureIndex == index ? 24 : 8,
                          decoration: BoxDecoration(
                            color: currentFeatureIndex == index
                                ? colorScheme.primary
                                : colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const Spacer(flex: 2),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureCard(_Feature feature) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final container = switch (feature.tone) {
      _FeatureTone.primary => colorScheme.primaryContainer,
      _FeatureTone.secondary => colorScheme.secondaryContainer,
      _FeatureTone.tertiary => colorScheme.tertiaryContainer,
    };

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(30 * (1 - value), 0),
            child: child,
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [container, container.withValues(alpha: 0.6)],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colorScheme.outline.withValues(alpha: 0.1),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                feature.icon,
                color: colorScheme.primary,
                size: 32,
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle(
                    style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ) ??
                        const TextStyle(),
                    child: AnimatedTextKit(
                      key: ValueKey(feature.title),
                      animatedTexts: [
                        TypewriterAnimatedText(
                          feature.title,
                          speed: const Duration(milliseconds: 60),
                        ),
                      ],
                      isRepeatingAnimation: false,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    feature.description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pageNavigator() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      alignment: Alignment.bottomCenter,
      padding: const EdgeInsets.all(24),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
            color: colorScheme.outline.withValues(alpha: 0.2),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _dots(),
            const SizedBox(width: 16),
            if (pageIndex == 0)
              FilledButton.icon(
                onPressed: () => changePage(1),
                icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                label: Text(S.current.Intro_Get_Started),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            if (pageIndex != 0)
              Row(
                children: [
                  FilledButton.tonal(
                    onPressed: () => changePage(pageIndex - 1),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    child: Text(S.current.Intro_Back),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => changePage(pageIndex + 1),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    child: Text(_nextButtonText),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _dots() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int index = 0; index < pageLength; ++index) _dot(index),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dot(int index) {
    final colorScheme = Theme.of(context).colorScheme;
    final isActive = pageIndex == index;

    return AnimatedContainer(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      height: 8,
      width: isActive ? 32 : 8,
      decoration: BoxDecoration(
        color: isActive ? colorScheme.primary : colorScheme.outlineVariant,
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}
