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

  // Layout wie build_stack_pdf() aus dem Flask-Projekt
  static const _columns = 4;
  static const _rows = 3;
  static const double _margin = 18;

  Future<Uint8List> _buildPdf(List<SpotifyTrack> tracks) async {
    // Eigene Schrift, damit auch Sonderzeichen in Titeln funktionieren
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(
        base: await PdfGoogleFonts.robotoRegular(),
        bold: await PdfGoogleFonts.robotoBold(),
      ),
    );
    final format = PdfPageFormat.a4.landscape;
    final cardW = (format.width - 2 * _margin) / _columns;
    final cardH = (format.height - 2 * _margin) / _rows;
    const perPage = _columns * _rows;

    for (var start = 0; start < tracks.length; start += perPage) {
      final batch = tracks.skip(start).take(perPage).toList();

      // Vorderseite: QR-Codes
      doc.addPage(_gridPage(format, cardW, cardH, batch,
          mirrorRows: false, card: (t) => _front(t, cardW, cardH)));

      // Rückseite: Zeilen gespiegelt (Duplex, lange Kante)
      doc.addPage(_gridPage(format, cardW, cardH, batch,
          mirrorRows: true, card: (t) => _back(t, cardW, cardH)));
    }
    return doc.save();
  }

  pw.Page _gridPage(
    PdfPageFormat format,
    double cardW,
    double cardH,
    List<SpotifyTrack> batch, {
    required bool mirrorRows,
    required pw.Widget Function(SpotifyTrack) card,
  }) {
    return pw.Page(
      pageFormat: format,
      margin: const pw.EdgeInsets.all(_margin),
      build: (_) => pw.Column(
        children: List.generate(_rows, (row) {
          final sourceRow = mirrorRows ? _rows - 1 - row : row;
          return pw.Row(
            children: List.generate(_columns, (col) {
              final i = sourceRow * _columns + col;
              return pw.Container(
                width: cardW,
                height: cardH,
                // gestrichelte Schnittlinien
                foregroundDecoration: pw.BoxDecoration(
                  border: pw.Border.all(
                    color: PdfColors.grey600,
                    width: 0.5,
                    style: pw.BorderStyle.dashed,
                  ),
                ),
                child: i < batch.length ? card(batch[i]) : null,
              );
            }),
          );
        }),
      ),
    );
  }

  pw.Widget _front(SpotifyTrack track, double cardW, double cardH) {
    final size = (cardW < cardH ? cardW : cardH) * 0.82;
    return pw.Center(
      child: pw.BarcodeWidget(
        data: track.url.isNotEmpty ? track.url : 'https://open.spotify.com/',
        barcode: pw.Barcode.qrCode(),
        width: size,
        height: size,
        drawText: false,
      ),
    );
  }

  pw.Widget _back(SpotifyTrack track, double cardW, double cardH) {
    final textWidth = cardW * 0.72;

    // Zone in Anteilen der Kartenhöhe, von oben gemessen
    pw.Widget zone(double top, double height, String text, double fontSize) {
      return pw.Positioned(
        left: (cardW - textWidth) / 2,
        top: cardH * top,
        child: pw.SizedBox(
          width: textWidth,
          height: cardH * height,
          child: pw.Center(
            child: pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              child: pw.SizedBox(
                width: textWidth,
                child: pw.Text(
                  text,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: fontSize,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    pw.Widget line(double top) => pw.Positioned(
          left: cardW * 0.18,
          top: cardH * top,
          child: pw.Container(
              width: cardW * 0.64, height: 0.6, color: PdfColors.grey500),
        );

    return pw.SizedBox(
      width: cardW,
      height: cardH,
      child: pw.Stack(
        children: [
          zone(0.14, 0.18, track.name, 15),
          line(0.37),
          zone(0.39, 0.22,
              track.releaseYear.isNotEmpty ? track.releaseYear : '—', 30),
          line(0.63),
          zone(0.68, 0.18, track.artists.join(', '), 13),
        ],
      ),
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
        ],
      ),
    );
  }
}
