import 'package:LenOS/docs_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool docs(String url) => DocsPage.isDocsUrl(Uri.parse(url));
  bool home(String url) => DocsPage.isHomeUrl(Uri.parse(url));

  test("the project's main page is the docs home", () {
    expect(DocsPage.homeUrl.toString(), 'https://github.com/Pyrophany/LenOS');
    expect(home('https://github.com/pyrophany/lenos/'), isTrue);
    expect(home('https://github.com/Pyrophany/LenOS#usage'), isTrue);
    expect(home('https://github.com/Pyrophany/LenOS/wiki'), isFalse);
  });

  test("only the project's pages open in the tab", () {
    expect(docs('https://github.com/Pyrophany/LenOS'), isTrue);
    expect(docs('https://github.com/Pyrophany/LenOS/wiki/Usage'), isTrue);
    expect(docs('https://github.com/Pyrophany/LenOS/blob/main/README.md'),
        isTrue);
    expect(docs('https://github.com/Pyrophany'), isFalse);
    expect(docs('https://github.com/Pyrophany/LenOS-other'), isFalse);
    expect(docs('https://example.com/Pyrophany/LenOS'), isFalse);
  });
}
