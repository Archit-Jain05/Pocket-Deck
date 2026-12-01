import 'package:pocketdeck/protocol/msg.dart';

MediaState media({String state = 'playing', String title = 'Weightless', double position = 42, double duration = 480, bool canSeek = true, String? art, bool? liked}) =>
    MediaState(state: state, title: title, artist: 'Marconi Union', app: 'Spotify', position: position, duration: duration, canSeek: canSeek, art: art, liked: liked);

const nothing = MediaState(state: 'stopped', title: '', artist: '', app: '', position: 0, duration: 0, canSeek: false);
