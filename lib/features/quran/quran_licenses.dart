import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Adds the Quran corner's fonts and texts to the app's licence page (Settings -> About -> Licences).
void registerQuranLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (pkg, file) in const [
      ('Amiri Quran font', 'assets/fonts/OFL-amiriquran.txt'),
      ('Noto Nastaliq Urdu font', 'assets/fonts/OFL-notonastaliqurdu.txt'),
      ('Scheherazade New font', 'assets/fonts/OFL-scheherazadenew.txt'),
      ('Fraunces font', 'assets/fonts/OFL-fraunces.txt'),
      ('Inter font', 'assets/fonts/OFL-inter.txt'),
      ('Newsreader font', 'assets/fonts/OFL-newsreader.txt'),
      ('Outfit font', 'assets/fonts/OFL-outfit.txt'),
      ('Lexend font', 'assets/fonts/OFL-lexend.txt'),
      ('Federo font', 'assets/fonts/OFL-federo.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([pkg], await rootBundle.loadString(file));
    }
    yield const LicenseEntryWithLineBreaks(['Quran and hadith texts'], '''
Arabic Quran text (Uthmani script and Indo-Pak "Nastaleeq" script, Hafs): King Fahd Glorious Quran Printing Complex,
Madinah (qurancomplex.gov.sa); the Indo-Pak text as converted to Unicode by github.com/fawazahmed0/quran-api.
English translation: Saheeh International. Urdu translations: Fateh Muhammad Jalandhry, Muhammad Taqi Usmani, Muhammad
Junagarhi, Mahmood-ul-Hassan, Abul A'la Maududi (also in Roman Urdu), Ahmed Ali; as published by tanzil.net and others.
Hadith: Sahih al-Bukhari in Arabic, English (Muhammad Muhsin Khan) and Urdu; for the texts about prayer also Sahih Muslim,
Jami at-Tirmidhi and Sunan an-Nasa'i.
Collected from the open datasets github.com/fawazahmed0/quran-api and github.com/fawazahmed0/hadith-api; the texts are
used verbatim; in the texts about prayer only the narrated words are shown and stray marks were removed. Recitation audio comes from cdn.islamic.network (Islamic Network).
The ayat after an unanswered "Did you pray?" are recited by Mishary Rashid Alafasy, the Urdu translation is read by
Shamshad Ali Khan; the recordings remain the copyright of their reciters.''');
    yield const LicenseEntryWithLineBreaks(['Sounds of prayer'], '''
"Hayya ala-s-salah" and "Hayya ala-l-falah" are cut from the recording "Azan.ogg" by Andrewler (Wikimedia Commons),
licensed under Creative Commons Attribution-ShareAlike 4.0 International (creativecommons.org/licenses/by-sa/4.0);
changed: two phrases cut out, faded and made equally loud. The two clips are available under the same licence.
The ayat as reminder sounds are recited by Abdur-Rahman As-Sudais and Yasser Al-Dosari; the phone fetches them from
everyayah.com when they are chosen. The recordings remain the copyright of their reciters.''');
    yield const LicenseEntryWithLineBreaks(['Sounds of the sky'], '''
Birds: recordings by Piotrek Zyla and Peter Cusack for Radio Aporee. Crickets: recording by Guillaume Capsowl Voisin. All from archive.org, where they are marked as public domain; shortened and joined into loops. The breeze is made by calculation.

The slow recitations on that page (Al-Husary, Al-Minshawi, Abdul Basit, mujawwad) come from everyayah.com and are fetched when first played.''');
    yield const LicenseEntryWithLineBreaks(['Words of dhikr'], '''
The words of dhikr through the day are spoken by Hamad Al-Duraihim, cut from "Hisn Almuslim Azkar Audio Collection"
(archive.org/details/mp3-smart-muzakir), which its uploader marks as public domain; changed: phrases cut out, faded and
made equally loud.''');
    yield const LicenseEntryWithLineBreaks(['Masjid list'], '''
Contains information from OpenStreetMap, © OpenStreetMap contributors, made available under the Open Database License 1.0
(openstreetmap.org/copyright, opendatacommons.org/licenses/odbl/1-0), and from Overture Maps Foundation places
(overturemaps.org): Meta and Microsoft under CDLA Permissive 2.0, Foursquare under the Apache License 2.0;
and from Foursquare Open Source Places (opensource.foursquare.com), Copyright 2024 Foursquare Labs, Inc., Apache License 2.0
(apache.org/licenses/LICENSE-2.0), selected and merged;
and from the Database of the Kingdom's mosques (King Abdulaziz City for Science and Technology and the Saudi Ministry
of Islamic Affairs, 2024), as published in Wikidata (wikidata.org), CC0 1.0.
The two were joined, duplicates removed and names shortened. The joined list is itself available under the Open Database
License 1.0; how it is made is in tool/masjids of the app's public repository.''');
    yield const LicenseEntryWithLineBreaks(['Weather'], '''
Weather on the always-on screen is based on data from MET Norway (api.met.no), licensed under Creative Commons
Attribution 4.0 International (creativecommons.org/licenses/by/4.0).''');
    yield const LicenseEntryWithLineBreaks(['Tafsir'], '''
Tafsir texts (Ibn Kathir in Urdu and English, Bayan-ul-Quran by Dr. Israr Ahmad, Ma'ariful Qur'an by Mufti Muhammad Shafi)
are fetched from the open Tafsir API (github.com/spa5k/tafsir_api), which takes them from quran.com and the Quranic
Universal Library (qul.tarteel.ai). Shown verbatim.''');
    yield const LicenseEntryWithLineBreaks(['Morning and evening adhkar'], '''
From Hisn al-Muslim (Sa'id ibn Ali ibn Wahf al-Qahtani), as structured by the Morning and Evening Adhkar DB
(github.com/Seen-Arabic/Morning-And-Evening-Adhkar-DB).

MIT License

Copyright (c) 2024 Seen Arabic

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.''');
  });
}
