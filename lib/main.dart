import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyWebViewApp());
}

class MyWebViewApp extends StatelessWidget {
  const MyWebViewApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TCG Cardify',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0A84FF)),
        useMaterial3: true,
      ),
      home: const WebViewShell(
        initialUrl: 'https://tcg-binder-portfolio-qesd.bolt.host/',
      ),
    );
  }
}

class WebViewShell extends StatefulWidget {
  final String initialUrl;
  const WebViewShell({super.key, required this.initialUrl});

  @override
  State<WebViewShell> createState() => _WebViewShellState();
}

class _WebViewShellState extends State<WebViewShell> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _isOffline = false;

  @override
  void initState() {
    super.initState();
    _checkConnectivity();

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    _controller = WebViewController.fromPlatformCreationParams(
      params,
      onPermissionRequest: (WebViewPermissionRequest request) {
        request.grant();
      },
    )
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            setState(() => _progress = p);
            if (p >= 60) {
              _hideSubscriptionUi();
            }
          },
          onPageFinished: (url) {
            _hideSubscriptionUi();
          },
          onUrlChange: (change) {
            _hideSubscriptionUi();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? false) {
              setState(() => _isOffline = true);
            }
          },
          onNavigationRequest: (request) async {
            final uri = Uri.parse(request.url);
            // Open tel:, mailto:, or external social links in native apps
            if (!['http', 'https'].contains(uri.scheme)) {
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              return NavigationDecision.prevent;
            }

            // Block external web checkout/payment pages on both Android & iOS
            final lowerUrl = request.url.toLowerCase();
            if (lowerUrl.contains('stripe.com') ||
                lowerUrl.contains('/checkout') ||
                lowerUrl.contains('/billing')) {
              return NavigationDecision.prevent;
            }

            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.initialUrl));
  }

  Future<void> _hideSubscriptionUi() async {
    const jsCode = '''
      (function() {
        const TARGET_SELECTORS = [
          'div[class*="rounded-2xl"][class*="border-amber-500/30"][class*="from-amber-500/10"][class*="to-orange-500/10"]',
          '[class="rounded-lg border text-card-foreground shadow-sm border-border bg-card relative overflow-hidden"]'
        ].join(', ');

        // 1. Inject persistent CSS rule so neither card flashes on screen
        const styleId = 'cardify-hide-sub-ui';
        if (!document.getElementById(styleId)) {
          const style = document.createElement('style');
          style.id = styleId;
          style.textContent = TARGET_SELECTORS + ' { display: none !important; visibility: hidden !important; }';
          (document.head || document.documentElement).appendChild(style);
        }

        // 2. Directly hide any rendered instances in the DOM
        function hideSubscriptionCards() {
          document.querySelectorAll(TARGET_SELECTORS).forEach(function(el) {
            el.style.setProperty('display', 'none', 'important');
          });
        }

        hideSubscriptionCards();

        // 3. Re-apply automatically when React switches routes or opens modals
        if (!window.__cardifySubObserver) {
          window.__cardifySubObserver = new MutationObserver(hideSubscriptionCards);
          if (document.body) {
            window.__cardifySubObserver.observe(document.body, { childList: true, subtree: true });
          }
        }
      })();
    ''';

    await _controller.runJavaScript(jsCode);
  }

  Future<void> _checkConnectivity() async {
    final result = await Connectivity().checkConnectivity();
    setState(() {
      _isOffline = result.contains(ConnectivityResult.none);
    });
  }

  Future<void> _reloadPage() async {
    await _checkConnectivity();
    if (!_isOffline) {
      await _controller.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (_progress < 100 && !_isOffline)
              LinearProgressIndicator(value: _progress / 100.0, minHeight: 3),
            Expanded(
              child: _isOffline
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.wifi_off_rounded, size: 64),
                            const SizedBox(height: 16),
                            const Text(
                              'No Internet Connection',
                              style: TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Please check your network settings and try again.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: _reloadPage,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _controller),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        height: 56,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 20),
              onPressed: () async {
                if (await _controller.canGoBack()) await _controller.goBack();
              },
            ),
            IconButton(
              icon: const Icon(Icons.arrow_forward_ios, size: 20),
              onPressed: () async {
                if (await _controller.canGoForward()) {
                  await _controller.goForward();
                }
              },
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _reloadPage,
            ),
            IconButton(
              icon: const Icon(Icons.ios_share),
              onPressed: () async {
                final currentUrl = await _controller.currentUrl();
                if (currentUrl != null) {
                  await Share.share(currentUrl);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}