import 'package:flutter/material.dart';

import '../look/look.dart';
import '../weather.dart';

/// Type a city, pick the match. Pops (place: it), (place: null) for "Turn
/// weather off", or nothing when backed out of. Only a submitted search is sent.
class CityPicker extends StatefulWidget {
  const CityPicker({super.key, required this.fetch, required this.canTurnOff});
  final Fetch fetch;
  final bool canTurnOff;

  @override
  State<CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends State<CityPicker> {
  List<Match> _found = const [];
  String? _note;
  var _search = 0; // only the latest search may answer

  Future<void> _submit(String text) async {
    final name = text.trim();
    if (name.isEmpty) return;
    final mine = ++_search;
    setState(() {
      _found = const [];
      _note = 'Searching…';
    });
    final found = await searchPlaces(name, widget.fetch);
    if (!mounted || mine != _search) return;
    setState(() {
      _found = found ?? const [];
      _note = found == null ? 'Couldn’t reach the weather service' : (found.isEmpty ? 'No city by that name' : null);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.bg,
          title: TextField(
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: _submit,
            decoration: const InputDecoration(hintText: 'City name', border: InputBorder.none),
          ),
          actions: [
            if (widget.canTurnOff) TextButton(onPressed: () => Navigator.pop(context, (place: null)), child: const Text('Turn weather off')),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (_note case final note?) ListTile(title: Text(note, style: const TextStyle(color: C.muted))),
            for (final m in _found)
              ListTile(title: Text(m.place.name), subtitle: Text(m.region, style: const TextStyle(color: C.muted)), onTap: () => Navigator.pop(context, (place: m.place))),
            const ListTile(title: Text('Weather data by Open-Meteo.com', style: TextStyle(color: C.muted))),
          ],
        ),
      );
}
