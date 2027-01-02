# Происхождение звуковых ресурсов

Реестр охватывает главное меню, Living Village, вооружение гражданских, способности священника, погоду, звуки природы и существующую запись колокола. Обязательность атрибуции и условия распространения сторонних записей указаны в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Игровые события, формат и технические замеры приведены в [манифесте](../../docs/audio_asset_manifest.md).

## Главное меню

Одобрены полные версии тем A, B, C и один мягкий клик из `Main_Menu_Audio_Selection.zip`. SHA‑256 архива — `992e68b63eea2c649977ed70df2f4b285bb679cba887d8ea3593fedd74f60401`. Темы перенесены с одобренных стерео WAV 24 бит / 48 кГц в Ogg Vorbis 48 кГц через FFmpeg/libvorbis с качеством 7. Дорожки закодированы по всей длине без дополнительной нормализации. WAV клика скопирован из того же набора побайтно.

| Игровой файл | Исходные записи | SHA‑256 игрового файла |
|---|---|---|
| `music/menu_theme_a_the_sleeping_evil.ogg` | VSCO 2 CE — виолончели, контрабас, альты. VCSL — орган, колокола. VocalSet — четыре гласных. | `e888f7ba0bf6f6489d8ec0fc8e687e890193f95513f753c37c48e5100dd3e26c` |
| `music/menu_theme_b_the_last_prayer.ogg` | VSCO 2 CE — виолончели, альты. VCSL — орган, смычковый псалтерий. Meta Nylon Guitar — щипки пальцем и медиатором. VocalSet — три гласных. | `09038e0ba417148b15d51499de5e650a71fccdeb05cc0da4075b4fb9819ef250` |
| `music/menu_theme_c_the_ancient_hunger.ogg` | VSCO 2 CE — виолончели, контрабас, альты, литавры. VCSL — орган, смычковый псалтерий. | `5d55a8db555152bef754b68a5c858ecf6aea5b33738d36ff68b30c55048d0c41` |
| `ui/ui_click_soft.wav` | VCSL — [деревянный щелчок](https://github.com/sgossner/VCSL/blob/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e/Idiophones/Struck%20Idiophones/Woodblock/wood_click3_vl1.wav) и [приглушённый рамочный барабан](https://github.com/sgossner/VCSL/blob/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e/Membranophones/Struck%20Membranophones/Frame%20Drum/HDrumL_HitMuted_v2_rr1_Sum.wav). Записи понижены по высоте, отфильтрованы и сведены в моно. | `392bf1af2fccfe2e405ffbd8316267fe0e43d3bb9347138f63c6a1969b06489c` |

- Инструментальные записи получены из [VSCO 2 Community Edition, 4403009](https://github.com/sgossner/VSCO-2-CE/tree/440300901dfe9275fd84e0b7763af1f8443ae62e), [Versilian Community Sample Library, c1ea7bc](https://github.com/sgossner/VCSL/tree/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e) и [Meta Nylon Guitar WAV, v1.0.0](https://github.com/facebookincubator/Meta-open-sound/releases/tag/meta-nylon-guitar-v1.0.0). Эти исходники выпущены под CC0 1.0.
- Темы A и B используют `m2_long_straight_u.wav`, `m4_long_straight_o.wav` и `m8_long_straight_u.wav`, тема A также использует `f1_long_straight_u.wav`. Вокал получен из [закреплённой подвыборки исходных WAV](https://github.com/mblackman/vocalset-vowel-voicebanks/tree/c48ab544e94e9788fec11be52b365026bb4a017c/source/vocalset). [VocalSet 1.2, CC BY 4.0](https://doi.org/10.5281/zenodo.1442513)
- Партитуры и код рендера подготовлены при помощи Codex. Записи аранжированы и обработаны локально с помощью Python, NumPy, SciPy и FFmpeg. Дорожки содержат детерминированно сгенерированные огибающие и реверберацию. Аудиогенеративная модель и синтез речи не применялись.

## Аудит Living Village

- Проверенная редакция — `living-village-audio-46-wav-fear-fix.zip`, SHA‑256 `e6a020c900a7da151efd285213d68e22eb7d7bc3a7c0aa3bb70a3c9b5b28b369`. Она включает исправленный лай 01/03 и возгласы испуга 02–05. Сверены SHA‑256 всех 46 WAV в ZIP, игровых копий и входных копий. Пять стонов и базовый ветер также сверены со своими промежуточными WAV.
- Все 46 файлов используют сторонние записи. Для звука применён детерминированный монтаж записей, в том числе для тревожного гула. Процедурного синтеза с нуля, генерации аудио через ИИ, TTS, использования предобученных аудиомоделей или обучения на датасетах в этой редакции не было. Codex помог написать и запустить скрипты. ElevenLabs и Freesound API в сборке не использовались.
- PowerShell, curl, 7‑Zip и ZIP в PowerShell использовались для получения и упаковки. Python 3.13 и PyAV 19.0.2 с FFmpeg декодировали пробы MP3 и FLAC в PCM. Node.js 24.22.3 выполнял локальный монтаж, запись RIFF/WAV PCM16 48 кГц и проверку. Шесть петель содержат метки `smpl`. Godot 4.7.2 использовался для проверки импорта и зацикливания. Программы обработки в поставку звуков не входят.
- Сохранённая в ходе аудита цепочка скриптов — `wav-helper.cjs` для WAV и фильтров второго порядка, `decode.py` и `decode-variants.py` для декодирования, `render.cjs` и `expand.cjs` для нарезки, ресэмплинга, фильтров, сведения, выравнивания RMS и пиков, огибающих и кроссфейдов. `render-dog-fix.cjs` заменил две записи лая, `render-fear-fix.cjs` переместил готовые голосовые отсчёты без слоя вдоха. Скрипты подготовки из рабочего журнала не являются зависимостью игры. Сверены конкретные файлы голосов внутри исходных архивов ArcadeParty, EmoPreben и artisticdude.
- Для Independent.nu подтверждены опубликованная маркировка CC0 переупаковки и разрешение оригинальной звуковой библиотеки. Архивная страница содержит `Slag 1` (16 дублей) и `Slag 2` (21 дубль). Первичные ZIP этих двух групп не удалось получить для побайтовой сверки. Автор второго слоя удара уточнил, что действующее разрешение CC0 заменяет старое уведомление внутри его архива. [Исходная страница Independent.nu](https://web.archive.org/web/20100307021017id_/http://www.johannespinter.com/inu/ljudbank.htm) · [Уточнение Iwan Gabovitch](https://opengameart.org/content/40-wet-towel-clubpoundhitattack-sounds).
- Freesound использовался как источник отдельных записей. В сборку вошли локальные MP3-превью с идентификаторами 536967, 318077 и 801377. Для 536967 использован доступный фрагмент после неполной загрузки, поэтому его SHA‑256 относится к байтам этой копии, а не ко всему файлу на сайте. Область разрешения и условия доступа к сервису описаны в [уведомлениях](THIRD_PARTY_NOTICES.md#freesound).

## Исходные записи и архивы

SHA‑256 относится к локальному скачанному исходнику или к исходному архиву, а не к игровому WAV. Коды источников в таблице игровых файлов связывают каждый WAV с автором, исходной страницей и лицензией. Для O01 также доступна [коллекция записей самого Fantozzi](https://freesound.org/people/Fantozzi/packs/10338/).

| Код | Исходник | Автор | Формат и размер исходной копии | SHA‑256 исходной копии | Лицензия на странице |
|---|---|---|---|---|---|
| B01 | Wind in shrub | Joseph Sardin | WAV, 34582104 байт | `b475ae35034865ecfdf1468886a0618adc960155c8a66924ed9b10025f3236c9` | [CC0 1.0](https://bigsoundbank.com/wind-in-shrub-s0907.html) |
| B02 | Walla Group: Averages Discussions | Joseph Sardin | WAV, 23106768 байт | `e9e8aef68275e44eef8803d37fb10bcab90eda9e15d640727378e38c19d776ba` | [CC0 1.0](https://bigsoundbank.com/walla-group-averages-discussions-s0684.html) |
| B03 | Creaking closet door | DenisChardonnet | WAV, 274666 байт | `8fc215ecdd15d6547c0a7d1920b77f1f91e7b63c40a3a88df5009318a9e03c73` | [CC0 1.0](https://bigsoundbank.com/grincement-de-porte-de-placard-s0305.html) |
| B04 | Small Stream #4 | Joseph Sardin | WAV, 30204182 байт | `6f1a83ee0d199dd70e8b06c4026a22433ca02e46307d5f514e68619933e40419` | [CC0 1.0](https://bigsoundbank.com/small-stream-4-s1354.html) |
| B05 | Wind in the Trees | Joseph Sardin | WAV, 41941854 байт | `0977950ade4efe3c1a975c4c7c983b1487bfeb4adb456895e4d0b637ba81373b` | [CC0 1.0](https://bigsoundbank.com/forest-wind-in-the-trees-s0904.html) |
| B06 | Wind in Tall Grass | Joseph Sardin | WAV, 16341632 байт | `e45986e15436ea41af289fb929524df889c1f3204e263fd6b1231d4140b11da1` | [CC0 1.0](https://bigsoundbank.com/wind-in-tall-grass-s0908.html) |
| B07 | Carrion Crow #3 | Le tiroir du fond | WAV, 392316 байт | `46bc06fea635eefeafe35751c175dea30b6cd47c03695bbf24b3ecd81cf8ea42` | [CC0 1.0](https://bigsoundbank.com/carrion-crow-3-s3463.html) |
| B08 | Carrion Crow #2 | Le tiroir du fond | WAV, 295296 байт | `2680598b1e8d844bb657b527870e80c1ca2c77bc4b9d6d4b3372127125aa6f05` | [CC0 1.0](https://bigsoundbank.com/carrion-crow-2-s3462.html) |
| B09 | Carrion Crow #4 | Le tiroir du fond | WAV, 1043564 байт | `664c77b14d604105336b5a83a028b854e614a84299ddc8a2adc508e3341356f4` | [CC0 1.0](https://bigsoundbank.com/carrion-crow-4-s3464.html) |
| B10 | Robin #4 | Joseph Sardin | WAV, 449752 байт | `02276115894a2ecda9e771b98f4b24be6d0946982d51425a37d41797d0cb46b4` | [CC0 1.0](https://bigsoundbank.com/robin-4-s1670.html) |
| B11 | Robin #3 | Joseph Sardin | WAV, 461602 байт | `d3efbf28cbc64fe499e4b684fb7fb231393ee19b82e5bf2f305b300ccffca58d` | [CC0 1.0](https://bigsoundbank.com/robin-3-s1669.html) |
| B12 | Robin #1 | Joseph Sardin | WAV, 328880 байт | `527d4cd5b3bff4334a976d19273866313b253960488613dc9edc6b43791d4b6b` | [CC0 1.0](https://bigsoundbank.com/robin-1-s1667.html) |
| B13 | Eurasian Blackcap #1 | Le tiroir du fond | WAV, 908452 байт | `174a4aa89ff166bd8838f71052b1c4f76f5964fcb15fd24931d5ad421233fd7e` | [CC0 1.0](https://bigsoundbank.com/eurasian-blackcap-1-s3466.html) |
| B14 | Barking Dog #1 | Joseph Sardin | WAV, 35091912 байт | `5aa8c48e9b4458dab20f624340a87c4dbfe07e9bc1b3c2be4a93da55e957a990` | [CC0 1.0](https://bigsoundbank.com/barking-dog-s0916.html) |
| B15 | Barking Dog #2 | Joseph Sardin | WAV, 5344242 байт | `0100921b39362744e7038e3ccc9f222a205f58c9782fd6b46df4e74604780df7` | [CC0 1.0](https://bigsoundbank.com/barking-dog-2-s2954.html) |
| B16 | Fireplace #3 | Joseph Sardin | WAV, 52311100 байт | `7380e7dd9942acf261e5a28d66be8c95f4ad5641b6066a97772d8f9a3e65c51f` | [CC0 1.0](https://bigsoundbank.com/fireplace-3-s2855.html) |
| F01 | Indistinct deep male mumble | dynamique | MP3-превью, доступный локальный фрагмент, 417792 байт | `2876a8585d9b62deab2caaf26258c2105fcf78b34059bf59e3b0419e91a3a844` | [CC0 1.0](https://freesound.org/people/dynamique/sounds/536967/) |
| F02 | Whimper_Gasp_1_Male | Drkvixn91 | MP3-превью, 24212 байт | `9148ed58562b0ce640efd3f88bfa368417226f64288bbf97f8e9ac98b4e57fad` | [CC0 1.0](https://freesound.org/people/Drkvixn91/sounds/318077/) |
| F03 | Fear - Gasp | Sadiquecat | MP3-превью, 8688 байт | `1125b6c6a02a5effc1e2214af82a7621a7f5b24ab6cac3131f5ca3493c30c1a0` | [CC0 1.0](https://freesound.org/people/Sadiquecat/sounds/801377/) |
| O01 | Fantozzi’s Footsteps (Grass/Sand & Stone) | Fantozzi, подготовка архива qubodup | `Fantozzi-footsteps.7z` (FLAC), 476363 байт | `415d360e0911c1c1c5355ee94023b772e6f4044f59b9b580610e7dbffd1840fd` | [CC0 1.0](https://opengameart.org/content/fantozzis-footsteps-grasssand-stone) |
| O02 | Zombie / Skeleton / Monster Voice Effects | ArcadeParty | `Voice Effects Zombie-Skeleton-Monster Human Male.zip` (WAV), 2047881 байт | `041ef356efc5d947db903530d68eb55b7e6fbfb77b96fdd092ab81eb8be59d57` | [CC0 1.0](https://opengameart.org/content/zombie-skeleton-monster-voice-effects) |
| O03 | Zombie Moans 01 | EmoPreben | `zombiemoans_-_wav.zip` (WAV), 732642 байт | `013633f44207d221fbf764c4ecfd3f1a7c158423b7410f0e49527dd8c2f13df1` | [CC0 1.0](https://opengameart.org/content/zombie-moans-01-by-emopreben) |
| O04 | Zombies Sound Pack | artisticdude | `zombies.zip` (WAV), 4667201 байт | `8096ceeb4dac35d9eef9bfe0cc6649778d1eebf141b208d394ac338b9e5be314` | [CC0 1.0](https://opengameart.org/content/zombies-sound-pack) |
| O05 | 37 hits/punches | Independent.nu, загрузка qubodup | `independent_nu_ljudbank-hits_and_punches.7z` (FLAC), 1684480 байт | `641c65d2e1a00002171c23e2c6fa14e925ae4c12db09d3f79d130a4538916032` | [CC0 1.0](https://opengameart.org/content/37-hitspunches) |
| O06 | 40 wet towel club/pound/hit/attack sounds | Iwan Gabovitch (qubodup) | `wet_towel_on_body.7z` (FLAC), 3410439 байт | `bbb7041df68d5ae19358457d5ffa7f562ea143c85af40e999d719478f388ae7a` | [CC0 1.0](https://opengameart.org/content/40-wet-towel-clubpoundhitattack-sounds) |

## Игровые файлы Living Village

Для каждой строки применяются права всех перечисленных источников. В этой редакции все строки Living Village имеют подтверждённое по опубликованным разрешениям право на коммерческое использование, переработку и публичное распространение. Указание автора по CC0 добровольно. Хеш относится к WAV целиком.

| Игровой файл | Исходники и дубли | Обработка | SHA‑256 WAV |
|---|---|---|---|
| [`amb_wind_base_01.wav`](local/ambience/global/amb_wind_base_01.wav) | B01 | Участок с 52 с, обрезка низких и высоких частот, выравнивание, кроссфейд 4 с и перенос стыка. | `774986621c9b36b975992b7b04390163bf934ca628b0d909462b63d1f07a2d7f` |
| [`amb_village_distant_01.wav`](local/ambience/global/amb_village_distant_01.wav) | B02, F01, B03 | Тихий фон из групповой записи, три монтажные реплики и два скрипа. Фильтры, панорама, кроссфейд 4 с. | `93f88a3119b5e06af3abc63ab84a3e251e874cc78d426c3b9536c22b0a82758b` |
| [`amb_river_01.wav`](local/ambience/nature/amb_river_01.wav) | B04 | Промежуточная 60-секундная петля из исходника. Моно, участок с 12 с промежуточной петли, фильтры и кроссфейд 3,5 с. | `5b2182162a81212bffc963397d7337c08c66a5dda328d507e3f7fa8a552165d5` |
| [`amb_forest_01.wav`](local/ambience/nature/amb_forest_01.wav) | B05, B06, B03 | Сведение ветра в деревьях, ветра в траве и одного скрипа. Фильтры, панорама, кроссфейд 4 с. | `de5968d29a9cb1d5116e2fa588b28dbc0884c2f234a4e2370f6be4f90d8053ee` |
| [`amb_dark_drone_01.wav`](local/ambience/global/amb_dark_drone_01.wav) | B01 | Фрагмент ветра с 92 с, скорость 0,51, полосовая фильтрация, три резонаторных фильтра с модуляцией уровня, кроссфейд 4 с. Возбуждение резонаторов идёт от записи. | `b58cbc59232a56e1120edde350eadc99008ea1d2cba4d407c1978bcf12a45e9f` |
| [`env_crow_01.wav`](local/environment/animals/env_crow_01.wav) | B07 | Нарезка трёх окликов с 0,52 с источника, эквализация, огибающая. | `c8408c7c7f958539451aad080a1fe017bfd42f3d5e66867282440fd4fc29a357` |
| [`env_crow_02.wav`](local/environment/animals/env_crow_02.wav) | B08 | Нарезка с начала источника, коррекция тембра и огибающая. | `2f3221dbb03603222d714ead02b32e38eeede537b42204f214cbdd8a87f38b19` |
| [`env_crow_03.wav`](local/environment/animals/env_crow_03.wav) | B09 | Фрагмент с 3,03 с, коррекция тембра и огибающая. | `18aa1337f0553ebad6fd5d5a56fe54d5a8a1870532b7b9bab6ed650aab0652d1` |
| [`env_birds_01.wav`](local/environment/animals/env_birds_01.wav) | B10 и B11 | Монтаж двух фраз, пауза между ними, фильтрация и огибающие. | `f4da86eee09b1eca9ead2dd3f777c5e8d12b32bd6006bea5b33c64d8584858dc` |
| [`env_birds_02.wav`](local/environment/animals/env_birds_02.wav) | B12 и B11 | Монтаж двух фраз, пауза между ними, фильтрация и огибающие. | `78df4897c0dd01ea7f31bed5c913d62a3c70f15d2e58740f9dc26068fefe05b5` |
| [`env_birds_03.wav`](local/environment/animals/env_birds_03.wav) | B13 | Монтаж двух фраз, пауза между ними, фильтрация и огибающие. | `6cd3ab1705aa5645bc2f236776c96037939e214c7762a2c05bf9d6865943b07a` |
| [`env_dog_bark_01.wav`](local/environment/animals/env_dog_bark_01.wav) | B14 | Цельная пара окликов из участка с 47,70 с. Моно, фильтры и плавные края. | `f4442826573d6c239ad37c479098417ebd5f74e3097332c31b5c9d2f75d09485` |
| [`env_dog_bark_02.wav`](local/environment/animals/env_dog_bark_02.wav) | B15 | Два отдельных оклика из участков с 0,005 и 4,79 с. Фильтры, регулировка скорости и уровня. | `7e3ccfbd7cf38b8d48531b539789542fc6dde729f76af9cd5edb3879f8d6fa14` |
| [`env_dog_bark_03.wav`](local/environment/animals/env_dog_bark_03.wav) | B14 | Оклики из участков с 97,65 и 114,43 с сведены в моно. Фильтры и плавные края. | `fc58b0e634b35d0674a461b665a660315a8365f9454a07e92cb6948a86821f58` |
| [`env_fire_loop_01.wav`](local/environment/buildings/env_fire_loop_01.wav) | B16 | Участок с 67 с, моно, фильтры, мягкое ограничение пиков и кроссфейд 3,5 с. | `be43a78072af65596b8bcf83ce7065de1c361b8721045c7245c531c6000134b6` |
| [`human_chatter_01.wav`](local/units/humans/civilians/human_chatter_01.wav) | F01 | Короткие переставленные и местами обращённые фрагменты одного голоса с двумя тембрами. | `c1128ec1cdb1bb60a45e64d475ea14d821d0e110d042492db1a9b99a85d2a14e` |
| [`human_chatter_02.wav`](local/units/humans/civilians/human_chatter_02.wav) | F01 и B02 | Индивидуальная последовательность реплик из переставленных и частично обращённых голосовых фрагментов, с паузами и фильтрами. | `9e76daf25d014939c7856a6d8f701954dff2c231a5423a26e77e3d4ad8ea20fa` |
| [`human_chatter_03.wav`](local/units/humans/civilians/human_chatter_03.wav) | F01 и B02 | Индивидуальная последовательность реплик из переставленных и частично обращённых голосовых фрагментов, с паузами и фильтрами. | `181b39ddf42fb69716e05f18e177bfc415e2101234ec26910a9d6306083c9365` |
| [`human_chatter_04.wav`](local/units/humans/civilians/human_chatter_04.wav) | F01 и B02 | Индивидуальная последовательность реплик из переставленных и частично обращённых голосовых фрагментов, с паузами и фильтрами. | `0bcbd9db4b80d48555f2516d8c4b805cf38c1a97cc4fb8a4930576336773fab5` |
| [`footstep_dirt_light_01.wav`](local/environment/footsteps/footstep_dirt_light_01.wav) | O01, `Fantozzi-SandL2.flac` | Отдельный дубль. Декодирование, моносведение, фильтры с подъёмом низкой составляющей, огибающая. | `dc11c6814ed9382137ff8d22ccd4127dda020ce5e022d33ad5d81811d07654a1` |
| [`footstep_dirt_light_02.wav`](local/environment/footsteps/footstep_dirt_light_02.wav) | O01, `Fantozzi-SandR1.flac` | Отдельный дубль. Декодирование, моносведение, фильтры с подъёмом низкой составляющей, огибающая. | `e058f27a4a6a812a12dc56cb5318ac9f0c1c865f806447bf96e8e3fad53c7844` |
| [`footstep_dirt_light_03.wav`](local/environment/footsteps/footstep_dirt_light_03.wav) | O01, `Fantozzi-SandL1.flac` | Отдельный дубль. Декодирование, моносведение, фильтры с подъёмом низкой составляющей, огибающая. | `3d79d46c7e53f3a1b1a2fe002a6b625d14f5f8671a47351b0c9c540c94579ff7` |
| [`footstep_dirt_light_04.wav`](local/environment/footsteps/footstep_dirt_light_04.wav) | O01, `Fantozzi-SandR2.flac` | Отдельный дубль. Декодирование, моносведение, фильтры с подъёмом низкой составляющей, огибающая. | `726597d8de896902d3be6a240da25d7fe3375aee8f130a531e7334608f2ff07a` |
| [`footstep_dirt_light_05.wav`](local/environment/footsteps/footstep_dirt_light_05.wav) | O01, `Fantozzi-SandL3.flac` | Отдельный дубль. Декодирование, моносведение, фильтры с подъёмом низкой составляющей, огибающая. | `820c3d2c1e5d90f987ca486792d8a02d0526ef5ed9a07726f5f5b5765c230c0f` |
| [`footstep_dirt_light_06.wav`](local/environment/footsteps/footstep_dirt_light_06.wav) | O01, `Fantozzi-SandR3.flac` | Отдельный дубль. Декодирование, моносведение, фильтры с подъёмом низкой составляющей, огибающая. | `f21eb7f438d5bad91c8004e5d6b5e501fae92dcadb94a5e77d3508da7e005a9a` |
| [`human_fear_01.wav`](local/units/humans/civilians/human_fear_01.wav) | F02 и F03 | Две нарезки, вдох и возглас, после декодирования, эквализации и согласования уровней. | `ae9f22d717723b914cf09ac107d07c24f9d98580da5132e9346d35940f04d6d0` |
| [`human_fear_02.wav`](local/units/humans/civilians/human_fear_02.wav) | O02, `humanYell1.wav` | Нарезка, фильтры, изменение скорости. Отдельная дорожка вдоха удалена, начало возгласа перенесено на 70 мс при сохранении отсчётов голоса. | `9139c72bc654611c67299aae5e7416d928d2312b31c299b2dc055584cc28fb0a` |
| [`human_fear_03.wav`](local/units/humans/civilians/human_fear_03.wav) | O02, `humanYell2.wav` | Нарезка, фильтры, изменение скорости. Отдельная дорожка вдоха удалена, начало возгласа перенесено на 80 мс при сохранении отсчётов голоса. | `77f056f8b9537b2ad600e897988a105741fd8e8293725210462b1794a023e444` |
| [`human_fear_04.wav`](local/units/humans/civilians/human_fear_04.wav) | O02, `humanYell4.wav` | Нарезка, фильтры, изменение скорости. Отдельная дорожка вдоха удалена, начало возгласа перенесено на 70 мс при сохранении отсчётов голоса. | `98c8cec2505d08e7b357df06908cd5f4c2a2f80cae404930734d786e9858d049` |
| [`human_fear_05.wav`](local/units/humans/civilians/human_fear_05.wav) | O02, `humanYell5.wav` | Нарезка, фильтры, изменение скорости. Отдельная дорожка вдоха удалена, начало возгласа перенесено на 90 мс при сохранении отсчётов голоса. | `39653ee791173c1837a699a81d9e1ffadd641a2002f4b3324b2056306c70e9e3` |
| [`zombie_ordinary_idle_01.wav`](local/units/zombies/ordinary/zombie_ordinary_idle_01.wav) | O03, Track 5 / ZombieMoan1 | Стерео в моно, фильтры, оконный sinc при изменении скорости, огибающие и нормализация. Перенесён из версии со смонтированными голосовыми записями. | `d16324411fd1dd02f7c9557084d7fc9000b91ec410610df94ec015c89734e58a` |
| [`zombie_ordinary_idle_02.wav`](local/units/zombies/ordinary/zombie_ordinary_idle_02.wav) | O04, `zombie-16.wav` | Стерео в моно, фильтры, оконный sinc при изменении скорости, огибающие и нормализация. Перенесён из версии со смонтированными голосовыми записями. | `4341355e5d9b6dc421a93bf09047ccbe52021e3adb6f4a62c532752c175d33e3` |
| [`zombie_ordinary_idle_03.wav`](local/units/zombies/ordinary/zombie_ordinary_idle_03.wav) | O03, Track 6 / ZombieMoan2 | Стерео в моно, фильтры, оконный sinc при изменении скорости, огибающие и нормализация. Перенесён из версии со смонтированными голосовыми записями. | `d408d61b81056ec2feab814f565f53225832b39bf8bcddc7e76f9d796bd517c1` |
| [`zombie_ordinary_idle_04.wav`](local/units/zombies/ordinary/zombie_ordinary_idle_04.wav) | O04, `zombie-18.wav` | Стерео в моно, фильтры, оконный sinc при изменении скорости, огибающие и нормализация. Перенесён из версии со смонтированными голосовыми записями. | `7642b7dc0c7decbb55fccff5ff4467cfd8544815529d3b97c75d44972e891512` |
| [`zombie_ordinary_idle_05.wav`](local/units/zombies/ordinary/zombie_ordinary_idle_05.wav) | O03, Track 7 / ZombieMoan3 | Стерео в моно, фильтры, оконный sinc при изменении скорости, огибающие и нормализация. Перенесён из версии со смонтированными голосовыми записями. | `a2ebdf90725dd4db43dc4ecb6c6029e83eeb1639ccb2ec59ffd5eb1edcd8ab3e` |
| [`zombie_ordinary_attack_01.wav`](local/units/zombies/ordinary/zombie_ordinary_attack_01.wav) | O04, `zombie-22.wav` | Нарезка отдельного возгласа, моносведение, фильтрация, изменение скорости, огибающие и нормализация. | `7c79e94376fca91ecc33773b3072d845fc6bf5edbc8d8087267dd40119ff44f1` |
| [`zombie_ordinary_attack_02.wav`](local/units/zombies/ordinary/zombie_ordinary_attack_02.wav) | O04, `zombie-2.wav` | Нарезка отдельного возгласа, моносведение, фильтрация, изменение скорости, огибающие и нормализация. | `2ebff325e8a4075bb100e7802614b13d20fd33eb6d9edcb69f1f0752b65bf6df` |
| [`zombie_ordinary_attack_03.wav`](local/units/zombies/ordinary/zombie_ordinary_attack_03.wav) | O04, `zombie-8.wav` | Нарезка отдельного возгласа, моносведение, фильтрация, изменение скорости, огибающие и нормализация. | `59d2ee4089e3879d22c1ab58f3fa5018ee8d01fb2c46069ed305352b90400a7a` |
| [`zombie_ordinary_attack_04.wav`](local/units/zombies/ordinary/zombie_ordinary_attack_04.wav) | O04, `zombie-9.wav` | Нарезка отдельного возгласа, моносведение, фильтрация, изменение скорости, огибающие и нормализация. | `830b5a655c40b7f3214141679d9351a68fdb03ca9c7217fcc3959a9337579948` |
| [`zombie_ordinary_attack_05.wav`](local/units/zombies/ordinary/zombie_ordinary_attack_05.wav) | O04, `zombie-15.wav` | Нарезка отдельного возгласа, моносведение, фильтрация, изменение скорости, огибающие и нормализация. | `aa96afd7b132a33af2a8ae72570000c28ddf7accfa0c7d04850c887efaa1c99a` |
| [`combat_flesh_impact_01.wav`](local/combat/impacts/combat_flesh_impact_01.wav) | O05, `hit10.mp3.flac` + O06, `wet_towel_on_body-10.flac` | Декодирование, моносведение, фильтрация и сведение основного удара с приглушённым влажным слоем. Начала ударов согласованы по времени. | `b8cb7ba1db85928089c526d0be028af3436ce5943779f01e2bdbbc441eafb6db` |
| [`combat_flesh_impact_02.wav`](local/combat/impacts/combat_flesh_impact_02.wav) | O05, `hit02.mp3.flac` + O06, `wet_towel_on_body-02.flac` | Декодирование, моносведение, фильтрация и сведение основного удара с приглушённым влажным слоем. Начала ударов согласованы по времени. | `8b1d5b51cc3b0aaef61525f4dc870defe2ac5090c3ea569ca1814be966f08980` |
| [`combat_flesh_impact_03.wav`](local/combat/impacts/combat_flesh_impact_03.wav) | O05, `hit04.mp3.flac` + O06, `wet_towel_on_body-04.flac` | Декодирование, моносведение, фильтрация и сведение основного удара с приглушённым влажным слоем. Начала ударов согласованы по времени. | `33b360e2d692c423544dec88433e22d81c2474b0124bf7ba3a390c14846192d1` |
| [`combat_flesh_impact_04.wav`](local/combat/impacts/combat_flesh_impact_04.wav) | O05, `hit14.mp3.flac` + O06, `wet_towel_on_body-06.flac` | Декодирование, моносведение, фильтрация и сведение основного удара с приглушённым влажным слоем. Начала ударов согласованы по времени. | `62b413a5c21c467747ab01a5a176bcbf4477be52a4e230c2e0da3fb7261c7920` |
| [`combat_flesh_impact_05.wav`](local/combat/impacts/combat_flesh_impact_05.wav) | O05, `hit20.mp3.flac` + O06, `wet_towel_on_body-08.flac` | Декодирование, моносведение, фильтрация и сведение основного удара с приглушённым влажным слоем. Начала ударов согласованы по времени. | `7d5041f238f2210deb4dc3a9fc7d23160b794c585745c45f611983bcd6a478fe` |
| [`combat_flesh_impact_06.wav`](local/combat/impacts/combat_flesh_impact_06.wav) | O05, `hit31.mp3.flac` + O06, `wet_towel_on_body-16.flac` | Декодирование, моносведение, фильтрация и сведение основного удара с приглушённым влажным слоем. Начала ударов согласованы по времени. | `05a2f1434d838b81d85ac79e04f9556fbf71a4ac118c1ae7bc5c5d64be55ed93` |

## Вооружение гражданских

Набор собран локально на Python и NumPy через [build_civilian_weapon_audio.py](../../tools/build_civilian_weapon_audio.py). Варианты используют отдельные фиксированные начальные значения генератора. Шумы и резонансы создаются математически. Аудиогенеративный сервис, предобученная модель, набор обучающих данных и сторонние входы помимо указанных записей не применялись.

- В `*_impact_01.wav` и `*_impact_02.wav` для монстров добавлены короткие телесные слои из `combat_flesh_impact_01.wav` и `combat_flesh_impact_03.wav` соответственно. Игровые исходники остались неизменны. Оба используют записи **37 hits/punches** (Independent.nu, архив на OpenGameArt загрузил qubodup) и **40 wet towel club/pound/hit/attack sounds** (Iwan Gabovitch, qubodup), O05 и O06 выше. Выделен участок 119 мс около раннего транзиента, применены фильтр 170–2740 Гц, огибающая, нормализация исходного слоя и тихое смешивание с синтезом. Удары безоружного бойца используют исходное событие Living Village напрямую. [37 hits/punches](https://lpc.opengameart.org/content/37-hitspunches) · [Wet towel sounds](https://opengameart.org/content/40-wet-towel-clubpoundhitattack-sounds).
- В двух `torch_swing` и одной `torch_loop` использован существующий `env_fire_loop_01.wav` из **Fireplace #3** Joseph Sardin, источник B16. Применён фильтр 380–4800 Гц. Короткие фрагменты добавлены под огибающую взмаха. Для петли использован отрезок игрового источника с 9,2 с, перекрытие 0,65 с с косинусной кривой и мягкое сжатие одиночных громких щелчков. Исходный WAV для маяка остался прежним. [Карточка записи CC0](https://bigsoundbank.com/fireplace-3-s2855.html).
- Остальные слои и файлы полностью процедурные. Взмахи используют фильтрованные шумы с движущейся огибающей. Контакты сочетают импульсы и затухающие моды материала. Фазы лука и пращи используют огибающие трения, колебания струн, шорох и короткие импульсы. Для разовых клипов применены плавные края и нормализация по пику. Итог записан в моно PCM16, 48 кГц. [Список результатов с длительностью](../../docs/audio_asset_manifest.md#вооружение-гражданских).

Права на использованные исходники покрывает CC0 1.0. Для чистого процедурного материала нет условий стороннего аудио или лицензии аудиомодели. См. [условия распространения и атрибуции](THIRD_PARTY_NOTICES.md#вооружение-гражданских).

<details>
<summary>SHA‑256 готовых WAV в local/combat/civilians</summary>

```text
9d5b8e73684fa2f0d97193b9c78b7112856216a6f390e90c8950ac1588c082b6  axe_impact_01.wav
ea27ce082d019cde867cf6eb884ff087b80683f2bd6a29ef0dee95ac404270e0  axe_impact_02.wav
73b4479ee9e114bd27c9fc5639b9099261b2df36c3b42807449d8c6446c606dd  axe_swing_01.wav
c785a935ffd3e51355592c717f7dd1cb27c4cfa6226cdac3912947962f6f4824  axe_swing_02.wav
41fe0cec8e6fe5e2aa08715375ecc72d42a8d323104d902ce9c17f5d0f240dcf  bow_draw_01.wav
17f6f30c74edca181a28dab3798ac879de28d3a32a0b6788e005767f49ea949a  bow_draw_02.wav
84d512b5df26f4f5bd1a07c7fb24856963cf965ca74efe90f483f528ac3e1db6  bow_impact_01.wav
f2ba7d3b73e0748cdf4bd20783ff6be7ad1825125819d9e6b1d6dfb5377b3f5d  bow_impact_02.wav
d236cd449561fc6a82ec212f21f141c87f2c69276b6382469756ed5b58794967  bow_obstacle_01.wav
0627a134ee2d45d94008a060ba47ae32c871d758cf3bdf2b197b50720b8b346b  bow_obstacle_02.wav
bb64d67a7b9a9228bda883c39c91b3c8473aa8d44ea2c38edbdba62c8cf1fb37  bow_release_01.wav
196a99213e6c3b15d3434a61f1fdb14e64bc98de5d3a08065a1ccc0c1ba64313  bow_release_02.wav
6fe801e073bca2f5159bd9974dbd3e7e7cb736e4bef495ba0de29a84d69dc916  club_impact_01.wav
702d54196a95f912414e45ff9b9a1651aaafdd9e4725f7edb1f4b3f392a332a9  club_impact_02.wav
0d80557f26c86e7ef43d82d880e57895e843f03f63c541d998bad720a6265a2a  club_swing_01.wav
63105184ec448890238875e4b853429112523002d7c8a8b3b08dbd36974e8d4c  club_swing_02.wav
bf4431abb5966a45b90e5a8c0b24dda03ed9a6c8777653aaf7d5acd088c60cd9  hammer_impact_01.wav
36b3223c125099641eb46064701fad45b42fd6382e345089f4edc798f9bf6c0a  hammer_impact_02.wav
4ebead01b0471ce87300c3e45d22f9970d5155a73d2177d4dea5b825d93968f7  hammer_swing_01.wav
359e13fce6a5b0540eb1ba94e4554c3d3394aa5fe5386000d14e1bc19f99fbdb  hammer_swing_02.wav
902af2327b248909ebfc08091928c122cd93bd38c830489f8470c198e9a0f50c  pitchfork_impact_01.wav
9c133e751962e15e8ab19f90a44d963d7ead63e6e2f4ba7cb71d8d7e6add70ba  pitchfork_impact_02.wav
c09935125c78e48b2c8c12ffd46d91b77154b5dcac0562e994d42c2fac665da9  pitchfork_swing_01.wav
a842e9baad15f37acbc042369698aff84985b2055a166933052652a73a496d24  pitchfork_swing_02.wav
193b394c1bc2448e439f619f3c18b2cceb137b87dce834a425c348e46227754c  sling_impact_01.wav
2b4bd8a5119934519eb16b730f40b5a1fec741eaecaa9b2a7fbe95c4e7e12979  sling_impact_02.wav
c4bf672c616118cc0d364761d106662aea46dbfc4c96a6af953302cb9d2506ef  sling_obstacle_01.wav
fb406c04a4843185429c40e4e3d267b117054ade971bc65295440a550c80f4c8  sling_obstacle_02.wav
6aae71349610d9c7f85d2ae3e7c73b4b982f08706fa42551b4f81134ba84938c  sling_release_01.wav
da8dd2582b7694f53ba66d1f184edf247e7fb9d862ffbd20b1bd73facf13d12a  sling_release_02.wav
159637d56335bccbc6cfcce0be8c015ef740d3ec0efb59a425b8e8f02274c712  sling_wind_01.wav
30b80c8da54d3c06c5fb2033030b551685b3406790ba3bcbf364aab8504f4781  sling_wind_02.wav
7f4e0906d627959725e32bddc1286fdd3a054f7a38c09ffca813da58b3e7e24d  torch_impact_01.wav
59bf53e0f768ad24dc13cbb424932c4c3c303c0e6818f364bb1d97d7ff11c5e2  torch_impact_02.wav
97b69390475d9daf41f4245f8095c56c96995125082b34f367944f3ca4921eb2  torch_loop_01.wav
4fab0a06766ff99cc9b577221e2e9734587504e79b80fff703a8c4b8be79984b  torch_swing_01.wav
938d61eaec48985a3e0fd9baf1bc984e9611f18e71d5fb053d23df9eb67bdd04  torch_swing_02.wav
```

</details>

## Способности священника — IDEA-004

Обе записи созданы для проекта процедурным синтезом. [Рецепт сборки](../../tools/build_priest_ability_audio.py) написан с помощью Codex и запускается командой `python tools/build_priest_ability_audio.py`. Для поставленных файлов использован Python 3.12.16 и его стандартная библиотека. Скрипт смешивает фильтрованный шум с короткими перекрывающимися скользящими тонами и отражениями. Для Maledictum добавлена плавная низкочастотная волна. Хвост сводится к нулю, сигнал квантуется в PCM16 с запасом по пику. Пользовательские OGG и описания звуковых подборок использованы как художественные ориентиры.

Сторонних записей, библиотек семплов, импульсных откликов и музыкальных произведений в этих WAV нет. Код и дистрибутив Python в аудиофайлы не входят. Для изменения, коммерческой поставки игры и распространения этих двух WAV в репозитории условий от правообладателей сторонних записей и обязательной атрибуции нет. Отдельная публичная лицензия проекта на эти WAV не назначена. [Лицензия Python](https://docs.python.org/3/license.html)

| Игровой файл в `assets/audio/local/abilities/priest/` | Слои | SHA-256 исходного WAV |
|---|---|---|
| `priest_corruption_detected_01.wav` | Короткая вспышка из перекрывающихся тонов, фильтрованный воздух и девять отражений | `baf62e2f7edfeb197844f554bf597f3c2301b511e02899b84cff89a4de288ecf` |
| `priest_maledictum_succeeded_01.wav` | Нисходящая низкая волна, раскрытие светлых тонов, рассеянные остаточные вспышки и пятнадцать отражений | `e4a6afb63fb45491b885147da896c94194bb294e83ce3ae7a15d2a78f2448b82` |

## Погода Миссии №1

Восемь WAV созданы для проекта процедурным синтезом в Godot 4.7.2. [Генератор](../../tools/build_weather_audio.gd) использует фиксированные начальные состояния шума, фильтры, затухающие импульсы капель и огибающие громовых раскатов. У дождя стык петли сведён перекрытием 0,65 с. Ближний гром получает более быструю атаку и дополнительный шумовой треск. Дальний гром сводится мягче и тише на шине Ambience. Экспорт — PCM16, 24 кГц.

Файлы находятся в `assets/audio/local/ambience/weather/`. Все слои синтезированы локально. Сторонних записей, библиотек семплов, музыкальных произведений и обязательной сторонней атрибуции в этих файлах нет. Отдельная публичная лицензия проекта на них не назначена. [Привязки в игре](../../docs/audio_asset_manifest.md#погода-миссии-1)

| Файл | SHA‑256 |
|---|---|
| `rain_open_01.wav` | `9de94cd407cdd741e2552819124b44aa191e4028b9c20c5485f401126cd09ab7` |
| `rain_leaves_01.wav` | `9b56e3a8d7b7688cca32e1679bb7f88cabf546a927b7036505f925043f318f7a` |
| `rain_roof_01.wav` | `844b4df09ecfe7e86c5c964181942488bdb0cf81669f3d7e6c64f0e517d90fd4` |
| `rain_water_01.wav` | `eed4f7092b6f5fadae328bce7adc0f273d9762d9e0a9ac65897924c14f6372eb` |
| `thunder_near_01.wav` | `e9966580b9f745dbec6774dfd576a6420dc0bed31893e475b5dfe1e334e562a4` |
| `thunder_near_02.wav` | `1db007dd2747f8738ec1e14125e6e58b6e71a30cebc6fca64b3b758823efa5f5` |
| `thunder_far_01.wav` | `c592327cfe18b9fa30546b19d072f9f3aa7ffd7f407fc826c45ed75d23964487` |
| `thunder_far_02.wav` | `871910bba8c2d5c4566f836e30bd9d1e84ffa77eb2ddceae3ba6d54116817ba8` |

## Звуки природы Миссии №1

Восемь эффектов в [local/environment/wildlife](local/environment/wildlife/) сгенерированы для проекта в OpenAI Sound по текстовому описанию каждого звука. Каждый исходник — отдельный WAV. Сторонние записи, музыка, голосовые диалоги и образцы чужих звуков не использовались. Основание использования результата в игре и распространения в составе сборки — [условия OpenAI, раздел Content](https://openai.com/policies/terms-of-use/) с учётом [условий сервиса](https://openai.com/policies/service-terms/). В отношениях с OpenAI права на результат принадлежат пользователю в пределах применимого права. Отдельных лицензий и обязательных уведомлений для сторонних слоёв у этих файлов нет. При описании происхождения указывать генерацию ИИ.

Обработка — сведение в моно, отбор фрагмента, подавление частот ниже 120 Гц и выше 11,5 кГц, короткие плавные края, выравнивание уровня и мягкое ограничение пиков. Хеши относятся к игровым WAV PCM16, 48 кГц. Для прежних голосов птиц и ворон действует раздел Living Village.

| Игровой файл | SHA-256 |
|---|---|
| `hen_01.wav` | `f6ecbbd80213a3f722d3d45f270bc0fa6a28b663fe853142be4802add3f42b81` |
| `frog_01.wav` | `8ccbdee8c31b57d34244a3d663081e1b7064d8da5ce11fb9589e3d193f90ea7b` |
| `wings_01.wav` | `e5f2bb3acdfdf10a46d577427db20291e50f0abc62876f310c4941c101dfd8a4` |
| `flies_01.wav` | `eac08cdef56f8f0a206fdbc4a1ac0cd86bb2b3a42a7a919c3e748bc3e5796f4d` |
| `field_01.wav` | `839ed31acee9ba415926010374ab04215f8edb5ec44daa1fca3f5324bcbf3ec8` |
| `wood_01.wav` | `54ef8daba6b7afa231a03c1276630c425244386710058803dc00ef70680f51bb` |
| `splash_01.wav` | `cf68ae3a8f6dc68ab72fa7b08e089bc4fbd4c4393fabafd9eca22e9749e41cea` |
| `branch_01.wav` | `723c851703e7542ce5eefbd5ec2bba0d21c5118c3147d5ceee56b77ce707085b` |

## Скрежет дерева развития юнитов

[Игровой WAV](local/ui/ui_unit_tree_wood.wav) сгенерирован в OpenAI Sound по текстовому описанию медленного изгиба сухой мёртвой древесины. Использован одобренный оригинал без обработки и сторонних записей. SHA‑256 `704d566c0e7532c21fa199714dca2c86432685b70b1e3498f496c83e05ffe5d4`. Для записи действуют те же [условия OpenAI](https://openai.com/policies/terms-of-use/) и [условия сервиса](https://openai.com/policies/service-terms/), что и для звуков природы Миссии №1.

## Существующий колокол

| Игровой файл | Что установлено | Автор, исходник, лицензия и уведомления | Статус распространения |
|---|---|---|---|
| [`church_bell.wav`](church_bell.wav) | WAV PCM16, моно, 24 кГц, 7,8 с. SHA‑256 `577d14ca340fe990b3a48f2c876f88e413c95278022c49d5082a95ba1062cc6e`. В Git впервые добавлен в `28f414b3225ab009f4e94616a090dc7f50e35114`. В WAV присутствуют только чанки `fmt ` и `data`. | Имя автора, исходная запись, URL, лицензия, атрибуция и обработка до добавления в Git не установлены. Автор коммита не считается автором записи. | **Проверить перед публичным распространением самого WAV или сборки с ним.** Существующее локальное воспроизведение и синхронизация колоколов используют этот файл. |

## Пополнение реестра

Для новой или заменённой записи сохранить игровой путь и хеш, авторов и исходные URL каждого слоя, доказательство выбранной лицензии, формат получения, обработку, условия атрибуции и распространения. Если разрешение отсутствует или противоречиво, указать, что именно нужно подтвердить перед публичным распространением. Для локальной разработки оставить доступный ресурс в принятой структуре. Лицензионные тексты и обязательные уведомления хранить рядом со звуками и включать в поставку, когда это требуется условиями источника.
