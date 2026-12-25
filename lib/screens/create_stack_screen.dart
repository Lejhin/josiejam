import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/spotify_models.dart';
import '../services/spotify_api_service.dart';

class CreateStackScreen extends StatefulWidget {
  const CreateStackScreen({super.key, required this.api, required this.connected});

  final SpotifyApiService api;
  final bool connected;

  @override
  State<CreateStackScreen> createState() => _CreateStackScreenState();
}

class _CreateStackScreenState extends State<CreateStackScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final input = _controller.text.trim();
    final match = RegExp(r'^https?://open\.spotify\.com/playlist/([A-Za-z0-9]+)(?:\?[^\s]*)?$')
        .firstMatch(input);
    if (match == null) {
      setState(() => _error = 'Bitte einen gültigen Spotify-Playlist-Link eingeben.');
      return;
    }
    if (!widget.connected) {
      setState(() => _error = 'Bitte zuerst Spotify verbinden.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final playlistId = match.group(1)!;
      final tracks = await widget.api.fetchPlaylistTracks(playlistId);
      if (tracks.isEmpty) {
        setState(() {
          _error = 'Die Playlist enthält keine abrufbaren Tracks.';
        });
        return;
      }
      final pdfBytes = await _buildPdf(tracks);
      await Printing.layoutPdf(onLayout: (_) async => pdfBytes, name: 'josiejam-karten.pdf');
    } on SpotifyApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'PDF konnte nicht erstellt werden: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List> _buildPdf(List<SpotifyTrack> tracks) async {
    final doc = pw.Document();
    const columns = 4;
    const rows = 3;
    const perPage = columns * rows;
    final pageFormat = PdfPageFormat.a4.landscape;

    for (var start = 0; start < tracks.length; start += perPage) {
      final batch = tracks.sublist(start, (start + perPage).clamp(0, tracks.length));

      // Front page: QR codes
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(18),
          build: (context) {
            return pw.GridView(
              crossAxisCount: columns,
              childAspectRatio: (pageFormat.availableWidth / columns) / (pageFormat.availableHeight / rows),
              children: List.generate(perPage, (index) {
                if (index >= batch.length) {
                  return pw.Container(decoration: _cardDecoration());
                }
                final track = batch[index];
                return pw.Container(
                  decoration: _cardDecoration(),
                  padding: const pw.EdgeInsets.all(8),
                  child: pw.Center(
                    child: pw.BarcodeWidget(
                      data: track.url.isNotEmpty ? track.url : 'https://open.spotify.com/',
                      barcode: pw.Barcode.qrCode(),
                      width: 120,
                      height: 120,
                      drawText: false,
                    ),
                  ),
                );
              }),
            );
          },
        ),
      );

      // Back page: mirrored rows for long-edge duplex
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(18),
          build: (context) {
            final reordered = <SpotifyTrack?>[];
            for (var row = 0; row < rows; row++) {
              final sourceRow = rows - 1 - row; // mirror rows
              for (var col = 0; col < columns; col++) {
                final idx = sourceRow * columns + col;
                reordered.add(idx < batch.length ? batch[idx] : null);
              }
            }
            return pw.GridView(
              crossAxisCount: columns,
              childAspectRatio: (pageFormat.availableWidth / columns) / (pageFormat.availableHeight / rows),
              children: reordered.map((track) {
                if (track == null) return pw.Container(decoration: _cardDecoration());
                final artists = track.artists.join(', ');
                return pw.Container(
                  decoration: _cardDecoration(),
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.Text(
                        track.name,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                        maxLines: 3,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Container(height: 0.6, width: 60, color: PdfColors.grey500),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        track.releaseYear.isNotEmpty ? track.releaseYear : '—',
                        style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Container(height: 0.6, width: 60, color: PdfColors.grey500),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        artists,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                        maxLines: 2,
                      ),
                    ],
                  ),
                );
              }).toList(),
            );
          },
        ),
      );
    }

    return doc.save();
  }

  pw.BoxDecoration _cardDecoration() {
    return pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
      color: PdfColors.white,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Stack')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Playlist-Link eingeben. Die App erstellt ein PDF mit QR-Codes (Vorderseite) und '
            'Titel/Interpret/Jahr (Rückseite) zum beidseitigen Drucken (lange Kante).',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            decoration: const InputDecoration(
              labelText: 'Spotify-Playlist-Link',
              hintText: 'https://open.spotify.com/playlist/…',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: TextStyle(color: Colors.red.shade700)),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : _generate,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_outlined),
            label: Text(_busy ? 'PDF wird erstellt…' : 'PDF erstellen / öffnen'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Hinweis: Playlist-Berechtigungen müssen beim Spotify-Login erteilt sein. '
            'Wenn eine Playlist nicht lädt, verbinde Spotify in den Einstellungen neu.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}
