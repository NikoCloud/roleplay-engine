import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'card.dart';

const _tooBig = 40 * 1024 * 1024;

/// Downloads the card behind a link the user pasted. It can be a link to the
/// file, or to a character's page on a site whose files are public.
Future<({String name, Uint8List bytes})> cardFromLink(
  String link, {
  http.Client Function()? newClient,
}) async {
  final address = cardFileAt(link);
  if (address == null) {
    throw const CardException("That doesn't look like a link.");
  }
  final client = (newClient ?? http.Client.new)();
  try {
    final response = await client
        .send(http.Request('GET', address))
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw CardException(switch (response.statusCode) {
        404 || 410 => 'There is no card at that link.',
        401 || 403 || 429 =>
          "That site doesn't let apps download this. Download it in your "
              'browser, and then import the file.',
        final status => 'The site had a problem (error $status).',
      });
    }
    final bytes = BytesBuilder(copy: false);
    await for (final piece in response.stream.timeout(
      const Duration(seconds: 30),
    )) {
      bytes.add(piece);
      if (bytes.length > _tooBig) {
        throw const CardException(
          'That file is too big to be a character card.',
        );
      }
    }
    final file = bytes.takeBytes();
    if (response.headers['content-type']?.contains('text/html') ?? false) {
      throw const CardException(
        'That link opens a page, not a card. Copy the link of its download '
        'button instead.',
      );
    }
    return (name: address.pathSegments.lastOrNull ?? '', bytes: file);
  } on TimeoutException {
    throw const CardException('The site took too long to answer.');
  } on IOException {
    throw const CardException("That site couldn't be reached.");
  } on http.ClientException {
    throw const CardException("That site couldn't be reached.");
  } finally {
    client.close();
  }
}

/// Where the card file for a link is, or null when it isn't a link.
Uri? cardFileAt(String link) {
  final text = link.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null ||
      !uri.host.contains('.') ||
      !const ['http', 'https'].contains(uri.scheme)) {
    return null;
  }
  final host = uri.host.replaceFirst('www.', '');
  final path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  return switch ((host, path)) {
    (
      'chub.ai' || 'characterhub.org' || 'venus.chub.ai',
      ['characters', final maker, final name, ...],
    ) =>
      Uri(
        scheme: 'https',
        host: 'avatars.charhub.io',
        pathSegments: ['avatars', maker, name, 'chara_card_v2.png'],
      ),
    ('realm.risuai.net', ['character', final id, ...]) => Uri(
      scheme: 'https',
      host: 'realm.risuai.net',
      pathSegments: ['api', 'v1', 'download', 'png-v3', id],
      queryParameters: {'non_commercial': 'true'},
    ),
    // The page around a file, instead of the file.
    ('github.com', [final owner, final repo, 'blob', ...final rest]) => Uri(
      scheme: 'https',
      host: 'raw.githubusercontent.com',
      pathSegments: [owner, repo, ...rest],
    ),
    ('huggingface.co', [final owner, final repo, 'blob', ...final rest]) =>
      uri.replace(pathSegments: [owner, repo, 'resolve', ...rest]),
    _ => uri,
  };
}
