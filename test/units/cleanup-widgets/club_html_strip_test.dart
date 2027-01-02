import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/widgets/forum/club_html_webview.dart';

void main() {
  test('club HTML loses its scripts and inline event handlers', () {
    const html = '<p onclick="steal()">Hi</p><SCRIPT type="x">alert(1)</script>'
        "<img src=a.png onerror='x()'><a href=\"https://myanimelist.net\" onmouseover=go>link</a>";
    expect(ClubHtmlWebView.stripScripts(html),
        '<p>Hi</p><img src=a.png><a href="https://myanimelist.net">link</a>');
  });

  test('ordinary club HTML is left as it is', () {
    const html = '<b>Welcome</b> to the <i>club</i>, <a href="/forum">one</a>';
    expect(ClubHtmlWebView.stripScripts(html), html);
  });
}
