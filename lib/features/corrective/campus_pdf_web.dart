import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

class CampusPdf extends StatelessWidget {
  const CampusPdf({super.key});

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      frame.title = 'Kuala Lumpur campus map PDF';
      frame.src = Uri.parse(web.document.baseURI)
          .resolve('KLCampusMap.pdf')
          .toString();
      frame.style.border = '0';
    },
  );
}
