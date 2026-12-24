# Guard AI — canonical confirmed design

> Канонические решения о стражниках и их местных знаниях приведены ниже. Датированные результаты относятся к соответствующим сценариям. Раннюю приёмку см. в [истории прототипа](archive/prototype.md#состояние-прототипа-на-15112026). [Укрытия и штурмы](interactive_buildings.md).


> **Внешняя ORGANIZED_DEFENSE.** Два фланга и южный подход прикрывают [три сектора обороны](organized_defense.md#idea-005--последний-рубеж). Жители физически прибывают к церкви и вооружаются по правилам своей роли.

> **IDEA-005.** Свободные местные стражники могут укреплять секции после своих боевых обязанностей. Прибывшие стражники используют штатный бой в составе одного внешнего отряда и обмениваются только собственными обнаружениями. Задачи местного гарнизона, доклады и сопровождение им не назначаются. [Последний рубеж](organized_defense.md#idea-005--последний-рубеж).

> **IDEA-004, этап 1.** Местное донесение может опознать разоблачённого носителя. Стражник хранит его личность отдельно от актуальности координат. Личный прямой обзор нужен для перехвата и стрельбы. После потери контакта действуют штатные расследование и поиск по последней известной позиции. Сведения передаются в местном радиусе с действующим ограничением ретрансляции. [Способности священника](priest_ai_design.md#idea-004--обнаружение-скверны-и-maledictum).


[Действующий порядок расследования и переходов тревоги](village_alert.md#81-утверждённый-дизайн-эскалации).

**Decision record:** 2026-11-04. **Implementation update:** 2026-11-04. Confirmed rules remain authoritative; current integration and validation are recorded in §13 and §18.

This is the authoritative specification for the confirmed guard behavior of **I'm a Monster**. It preserves the user's design decisions for future implementation. Where older design descriptions conflict, this specification controls the intended guard behavior; older implementation reports remain records of what the prototype actually does.

## 1. Status, context, and decision index

**CONFIRMED DESIGN** means approved behavior, not a working feature. **CURRENT IMPLEMENTATION** means source inspected in this repository on 2026-11-04. **NOT YET IMPLEMENTED** means a confirmed requirement is absent from that inspected architecture. **DEFERRED** means details remain undecided. **PROPOSED** means an unapproved suggestion; this document introduces no proposed gameplay decisions. Implementation structure may be hierarchical or compositional provided it preserves these semantics.

The game is a 2D top-down pixel-art tactical strategy in a medieval dark-fantasy village, simulated in real time with tactical pause. The player gives high-level monster orders rather than directly moving individual characters. Zombies are the only playable monster race in the first prototype. Monsters, guards, and civilians act autonomously; combat outcomes arise from individual real-time interactions, not an abstract comparison of total army power.

The first large village has approximately 30 inhabitants: 19 peasants, 5 artisans, 5 guards, and 1 priest. It contains homes, work areas, roads, gathering sites, a church/chapel, guard-post facilities, and an alarm bell. Preserve the existing five-guard, three-route patrol foundation and post/shift behavior. The small test map is a separate fixture, not a replacement for this population or patrol setup.

| Decision/status checklist | Status | Specification / implementation evidence |
|---|---|---|
| Local knowledge and ordinary LOS/reaction foundations | Confirmed; perception foundation implemented | §2; §13 |
| B2 — Reasonable Defender, contextual combat/retreat/pursuit | Confirmed; prototype integrated, numerical combat balance deferred | §2, §4 |
| Four alert levels, physical bell activation | Реализованы физический колокол и пороговый переход. Проверены разбор кода и запуск | §3, §13 |
| Nine conceptual guard states, separate behavioral dimensions | Confirmed; integrated in GuardAI | §5 |
| Bounded relevant tasks, interruption and contextual priorities | Confirmed; prototype integrated | §6 |
| Existing peaceful routes and post relief | Confirmed foundation; implemented | §3, §13 |
| ALARM territorial patrol and active civilian recruitment | Confirmed; prototype integrated | §3, §8 |
| Вооружение гражданских | В Миссии №1 реализованы гарантированная выдача при успехе, семь профилей и местный бой. | §9 |
| Individual follower behavior, cohesion and recovery | Confirmed; prototype integrated | §8, §10 |
| Provenance, one retransmission, assistance and local acknowledgements | Confirmed; guard relay protocol integrated; civilian legacy delivery retained | §7, §13 |
| Peer patrol cooperation and genuinely agreed dynamic waypoints | Confirmed; prototype integrated | §11 |
| Priest influence / non-combat boundary | Реализовано влияние на панику гражданских с предварительной формулой. B2 и тактический отход сохранены | [ИИ священника](priest_ai_design.md), §12 |
| ORGANIZED_DEFENSE general level and civilian arming | Реализована внешняя оборона в трёх секторах | [отдельная спецификация](organized_defense.md) |
| Автоматическое затухание глобальной тревоги | Отключено по утверждённому дизайну MVP | §3 |
| Точная настройка, вместимость очереди задач и числовой баланс | Отложены | §14 |
| Proposed alternatives | None approved or added by this record | Do not treat future proposals as confirmed |

**Navigation:** overview [GDD](game_design.md); source architecture and historical validation [TDD](technical_design.md); implemented large village [village simulation](village_simulation.md). The acceptance matrix is §15; the prompt coverage audit is §16; the change log is §17.

## 2. Foundational AI principles — CONFIRMED DESIGN

### 2.1 Local knowledge

A guard acts on personal observation, physically/audibly received reports, and plausible inference. There is no omniscient shared enemy tracker. Guards do not automatically know every zombie's position, distant combat outcomes, a lost target's current location, another guard's decisions, or the incident location merely because the village bell rang. Reports may be old, incomplete, uncertain, or inaccurate. Remembering a reference to an actor must not grant continuing access to hidden coordinates.

В Миссии №1 стража видит вперёд на 250 игровых единиц в полукруге 180°. При подозрении задний обзор составляет треть этой дальности, при тревоге — половину. В организованной обороне и последнем оплоте обзор круговой на 250 единиц. Здания и препятствия перекрывают линию видимости. Задержка распознавания и тактическая оценка сохраняются. Колокол сообщает об опасности, личное наблюдение и координаты врага требуют отдельных сведений.

До общего звона [краткий осмотр на шум боя](village_alert.md#краткий-осмотр-на-шум-боя) может приостановить мирный патруль и дежурство. Стражник сохраняет маршрут и задачу. Звук сам по себе не создаёт записи о противнике в памяти стражника.

При [крике очевидца](village_alert.md#реакция-на-крик-очевидца) свободный стражник смотрит в сторону сообщённой позиции. Договорённость о встрече с гонцом и личное обнаружение врага сохраняют приоритет.

Свободный стражник может также наблюдать [видимое превращение](village_alert.md#реакция-на-видимое-превращение). До появления зомби клип не даёт боевой цели или основания для доклада.

#### Осмотр на маршруте и посту

**Реализовано, подэтап 1.4.** В мирном патруле и при подозрении стражник осматривается на отмеченных точках наблюдения. Пока он идёт по дороге, приближается к посту или повторяет неудачный переход, плановых поворотов нет. У всех четырёх вариантов стражника одинаковые правила.

- На остановке от 1 с стражник сначала 0,35 с смотрит по ходу движения, затем поворачивается влево или вправо на 45° либо 90°. Сторона и угол выбираются один раз. Если остановка длится от 2,5 с, на её середине он переводит взгляд на 45° в противоположную сторону от исходного направления. За 0,25 с до выхода снова смотрит вперёд. При подозрении обычные 2–4 с сокращаются до 1,2–2,4 с, поэтому остаётся один боковой взгляд.
- Дежурный один раз поворачивается в сторону, когда прошло 35% очередной паузы во дворе продолжительностью от 1 с. Переходы по двору, срок дежурства и фактическая передача поста сменщику сохраняются.
- Поворачивается обычный [сектор зрения](combat_implementation.md#зрение-юнитов-в-миссии-1). Во время распознавания стражник удерживает текущее направление. При потере цели он продолжает оставшуюся часть остановки или идёт дальше. Если времени не хватило, на всю остановку есть один общий запас до конца распознавания и ближайшего решения ИИ, максимум `recognition_delay_max + decision_interval`. Новые мелькнувшие цели запас не обновляют.
- Принятая реакция на шум или видимое превращение отменяет оставшиеся повороты этой паузы. Бой, расследование, общая тревога и другие срочные задачи сохраняют приоритет. Прерванные повороты не копятся.

**Проверено в Godot 4.7.2 без отрисовки.** [Сценарий осмотра стражи](../tests/guard_scan_validation.gd) дважды прошёл 48/48. Проверены четыре варианта стражника, короткие и длинные остановки, тактическая пауза, потеря и подтверждение цели, череда трёх кратких появлений, недоступная точка, смена дежурного, шум, превращение и общая тревога. Смежные проверки зрения прошли 1189/1189, арбалетчика 86/86, шума 58/58, превращения 30/30. В коротком запуске Миссии №1 на трёх остановках отмечены повороты. Плавность в игровом масштабе, баланс скрытности, длительные смены и нагрузка при 200–500 жителях требуют отдельной проверки.

### 2.2 B2 — Reasonable Defender

Guards neither blindly attack every enemy nor automatically flee every dangerous encounter. They continually assess available evidence, known nearby allies, their own condition, tactical position, apparent threat scale, accessibility, and consequences. This model applies during investigation, combat, retreat, alarm attempts, assistance, and temporary group coordination.

Evaluate individual actors, weapons, positions, terrain, knowledge, and real interactions. Do not replace these decisions or combat outcomes with one rigid global army-strength number. This specification supplies no numeric combat balance or universal engagement threshold.

## 3. Village alert and patrol interaction — CONFIRMED DESIGN

Village alert is separate from any guard's state, task, group, or local knowledge.

| Village level | Meaning | Guard patrol response |
|---|---|---|
| `NORMAL` | Ordinary village life | Established patrol routes and guard-post/shift duties |
| `SUSPICION` | Первое личное обнаружение монстра или тела жителя стражником либо принятый им достоверный местный доклад | Intensified patrol, generally keeping familiar routes and territorial responsibilities; investigate, search, fight, or warn locally as justified |
| `ALARM` | Успешное физическое взаимодействие с колоколом | Defensive, flexible territorial patrol; adjust local routes to known incidents and accessible paths; watch civilians/nearby guards, recruit suitable companions, and cooperate temporarily when justified |
| `ORGANIZED_DEFENSE` | Немедленный переход при достижении порога отдельной шкалы после колокола | Физическое движение к церкви, вооружение по прибытии, самостоятельные решения стражи и местная оборона по [спецификации](organized_defense.md); исполнение подключено 08.11.2026 |

**Physical notification is mandatory:** incident scores, repeated sightings, accumulated reports, or information alone must not remotely or automatically activate village-wide ALARM. Подходящий NPC должен физически добраться до колокола и завершить взаимодействие. The bell can be inaccessible, the attempt interrupted, or the warning too late. ALARM does not automatically constitute ORGANIZED_DEFENSE.

Guards and the priest have priority for raising a credible alarm. Крестьяне и ремесленники также могут попытаться поднять тревогу, в том числе по редкой ветке личного обнаружения монстра, описанной ниже. Once the bell has already been activated, a duplicate raise-alarm task is unnecessary. Any guard learning that it has sounded must reevaluate the task using plausible information; the bell still does not disclose enemy coordinates.

At ALARM, a guard keeps general responsibility for the assigned territory, rather than automatically discarding every old route. Local detours, aid, recruitment, and cooperation are contextual. Do not concentrate all five guards at one incident or permanently abandon village sectors without a real reason. Patrols return through ordinary navigation, never teleportation.

**Уточнение утверждённого дизайна от 05.11.2026.** Условия переходов определены в [GDD §8.1](village_alert.md#81-утверждённый-дизайн-эскалации). При личном обнаружении или достоверном докладе стражник сразу регистрирует каждое уникальное тело и переводит деревню из `NORMAL` в `SUSPICION`. Один ограниченный поиск по доступным точкам может охватить несколько тел. Посильного противника стражник может победить по B2, затем завершает осмотр. Победа сохраняет право на проверку шанса по телу. Превосходящая угроза допускает отход и физический звон по B2 без ожидания проверки.

После завершённого осмотра и устранения непосредственной угрозы стражник оценивает до одной допустимой возможности на каждое новое тело крестьянина или ремесленника в миссии №1, пока `ALARM` не активирован и задача колокола ещё не выполняется. Шанс начинается с 15% и растёт на 10 процентных пунктов за каждое следующее уникальное тело этих ролей. Личное обнаружение тела жителя любой другой роли сразу даёт приоритетную задачу звона. При сообщении очевидца стражник сначала идёт проверить место. Если попытка звона не выбрана, стражник возвращается к патрулю по текущему уровню. Прерывание не завершает осмотр и не даёт повторных проверок. Регистрации сохраняются, а обработка оставшихся возможностей при смерти или переназначении остаётся деталью реализации.

B2, местная связь и память, прерывания, временные союзы, состав патрулей и обращение со спутниками действуют по остальным разделам этой спецификации. Местная победа или истечение личной задачи не понижают общий уровень. Редкое решение крестьян и ремесленников (2% при личном обнаружении живого монстра до колокола) остаётся отдельным от B2 и реакции священника. При достижении порога после звона меняется уровень. Дизайн мобилизации утверждён в [ORGANIZED_DEFENSE](organized_defense.md), физическое исполнение подключено 08.11.2026; единого командира нет.

**Подтверждённое уточнение пользователя 04.11.2026:** после колокола подготовительный сбор спутников имеет приоритет над старым SEARCH/INVESTIGATE. Личный непосредственный бой и необходимое отступление сохраняют приоритет безопасности. Без готового спутника стражник не выбирает добровольный поиск/расследование старого следа при ALARM; после ограниченной попытки сбора продолжает защитный патруль и приглашения, а не бесконечное ожидание.

Первое личное распознавание живого монстра или обнаружение тела стражником, равно как и достоверный местный доклад стражнику об одном из этих событий, сразу включает `SUSPICION` из `NORMAL`. Передача только между гражданскими остаётся местной. Общий уровень не раскрывает координаты или чужие наблюдения. Автоматического глобального понижения в MVP нет.

## 4. Individual tactical behavior — CONFIRMED DESIGN

### 4.1 Discovery, reports, and alarm decisions

**Новое подтверждённое и реализованное уточнение 04.11.2026:** непосредственный очевидец сначала предупреждает соседей и ищет ближайшую доступную стражу. После местной встречи крестьянин/ремесленник становится спутником до колокола; стражник ведёт расследование последней известной области, по пути предпочитает помощь свободного стражника и может приглашать других жителей. Сохраняются лимит двух гражданских и равноправие временного стражника-партнёра. Посильная встреченная опасность приводит к бою; превосходящая — к отходу и физическому колоколу. Победа требует повторного обследования района перед возвратом присутствующих участников к обычной жизни. Проверенный пустой район не доказывает убийство; неудача/таймаут не дают отбоя. Уточнение отменяет обязательный предварительный ALARM для этой местной группы и прежнее безусловное S до конца миссии у успешно проверенных участников. Полный общий отбой ALARM по-прежнему не определён. Реализация и проверка — [Технические сведения, §9.16](village_alert.md#916-свидетель-стража-местное-расследование-и-возврат-к-занятиям).

On personally discovering a threat, assess apparent enemy numbers/types, known nearby allies and their locations, personal condition/ability to continue, escape routes, position/terrain, manageability, and whether support, retreat, or warning is preferable. Possible responses include engagement, holding position, cautious observation, asking for assistance, tactical retreat, and seeking the bell. Decisions are dynamic rather than automatic outcomes of one fixed threshold.

A civilian report is evidence to assess, not proof that the entire village must be alerted. When safe and appropriate, the guard receives it, retains source/location/age/reliability, travels to inspect the area, checks what is actually there, and may fight a manageable isolated threat. A serious discovery can instead lead to retreat, help, or the bell. Investigation must remain interruptible by immediate danger.

Even defeating one zombie does not automatically require ringing the bell. Consider other known incidents, evidence of wider attack, whether the local threat appears contained, remaining uncertainty, personal condition, nearby allies, and the consequences of delaying warning. Do not assume a remote outcome is known or that finishing an investigation proves the enemy dead.

### 4.2 Tactical retreat

В Миссии №1 обычная стража принимает бой и при небольшом перевесе монстров. Здоровый стражник может встретить двух обычных зомби один, трое могут сразиться с четырьмя. Громила и обычный зомби вместе уже представляют критическую угрозу одиночке. Учитываются личное состояние, реальная поддержка и риск добивания. [Оценка боевой обстановки](combat_implementation.md#оценка-боевой-обстановки).

Изменение решения об отходе требует подтверждения через 0,35 с или позже. Спутники при помощи лидеру учитывают его подтверждённое решение. Начатый отход сохраняет окно в 2 с, при отсутствии маршрута или физической блокировке стражник может отбиваться. [Свобода действий](combat_implementation.md#свобода-действий).

Обычная стража, личная охрана и подкрепление используют [единые правила зрения жителей](game_design.md#зрение-юнитов-в-миссии-1). Во время начавшегося ближнего боя контакт проверяется по дистанции и преградам. При [побочном уроне без контакта](village_alert.md#реакция-на-внезапное-нападение) свободный патрульный или дежурный может повернуться к месту нападения. Для донесения требуется обычное подтверждение.

**Реализовано, подэтап 3.4.** В наружном бою до организованной обороны стражник получает один короткий отход при подтверждённой критической опасности. Порог оценки сил сохранён. Личный запрос помощи и решение идти к колоколу остаются у стражника. Новое правило действует при включённой местной оценке и не затрагивает личную охрану священника, подкрепление или отдельный манёвр арбалетчика.

- **Куда идти.** Стражник сравнивает доступные места рядом с двумя ближайшими боеспособными стражниками из местной выборки, у своего поста и у площадного колокола до тревоги. Он оставляет до товарища дистанцию встречи (24 единицы). Отступающий, идущий к колоколу, сам избегающий боя или уязвимый для одного удара союзник не служит прикрытием. Дальняя точка за пределами короткого манёвра не участвует.
- **Безопасность.** Для каждой точки проверяются достижимость и путь от текущего положения относительно распознанных угроз и ближних контактов. До ближайшей угрозы в конце пути должно остаться хотя бы 40 единиц, выигрыш — от 10. Учитываются выигрыш дистанции и длина пути. Когда опоры рядом нет, применяется [выбор свободного направления](village_alert.md#направление-бегства-и-опасность-на-пути) от ближайшего противника. Скрытый противник не отслеживается по живым координатам.
- **Срок.** Движение ограничено прежним окном в 2 с. При выборе цели учитываются скорость отхода и оставшееся время. На тактическом обновлении стражник проверяет оставшийся путь. Если тот перекрыт, допускается одна смена направления без продления срока. При повторном перекрытии или отсутствии выхода стражник держит место и может отбиваться. Арбалетчик вне контакта может стрелять с места.
- **После манёвра.** Если перевес сохраняется, при доступном безопасном пути стражник идёт к колоколу отдельной задачей. При уже поднятой тревоге или перекрытом пути он удерживает позицию. Вновь посильный бой допускает возвращение в схватку. Для нового отхода опасность должна снизиться. Повторный манёвр разрешается на тактическом обновлении без критической угрозы не раньше чем через 2 с после конца окна и последнего подтверждения опасности.

**Проверено в Godot 4.7.2 без графики.** [Сценарий 3.4](../tests/guard_retreat_validation.gd) прошёл 32/32. Проверены подход к товарищу и посту, перекрытие маршрута, ограничение времени и смены направления, пауза, самозащита в окружении и при повторном контакте, возвращение в бой с поддержкой, заблокированная и свободная дорога к колоколу, полный физический звон. В отдельных расстановках начальная угроза задана подтверждённой. Проверка лимита отхода начинается с первого наблюдения.

Вместе с проверками местной оценки, перемещения в бою, бегства гражданских, боевых позиций, погони, тревоги при гибели стражника и арбалетчика прошли 289/289. Импорт, штатный запуск игры, меню и Миссия №1 завершились с кодом 0. Остались диагностики сертификатов и навигационной сетки, при выходе из меню и части проверок Godot сообщал о неосвобождённых ресурсах. После остановки звука колокола при завершении его проверки в сценарии 3.4 последний запуск прошёл без сообщений об утечках. Нужна ручная оценка частоты отходов и повторных контактов в затяжной схватке. Нагрузка при 200–500 жителях не проверялась.

### 4.3 Bounded pursuit and lost-target search

**Реализовано, подэтап 3.5.** У обычной стражи с [местной оценкой сил](combat_implementation.md#оценка-боевой-обстановки) наблюдение, погоня и поиск имеют разные ограничения. В Миссии №1 правило действует до организованной обороны. У подкрепления и личной охраны священника остаются свои задачи.

**Миссия №1, исправлено 20.11.2026.** Стражник, который уже находится за границей своего патрульного района, может сблизиться с лично видимым противником поблизости. Действуют ограничения на длительность преследования и расстояние от точки его начала. При начале преследования внутри района действует и граница патруля. При первом сближении или потере текущей цели стражник учитывает расстояние до распознанных противников в поле зрения и [срочность помощи](combat_implementation.md#выбор-противника-и-взаимопомощь). Отход по B2 имеет приоритет.

- **Начало погони.** Наблюдение за далёким монстром и выстрелы с исходной позиции не расходуют 8 секунд погони. Отсчёт начинается с первого сближения. Исходная граница составляет 260 единиц, у мечника со щитом 208. После начала движения смена врага, в том числе при исчезновении предыдущего, сохраняет исходную точку и часы. Сохраняются особые условия при местном расследовании и защите здания от штурма.
- **Контакт.** Ближний бой приостанавливает часы один раз за физический шаг независимо от числа противников и от того, кто перехватил стражника. За уже преследуемой видимой целью можно сделать шаг в замахе. После разрыва контакта действует остаток времени.
- **Предел.** Если доступной альтернативы нет, стражник наблюдает до 3 секунд, затем может продолжить поручение или патруль даже при видимом противнике. На очередном тактическом решении он снова проверяет возможность сближения. Истечение времени погони не мешает отбиваться в контакте или стрелять с места. Приоритет явной опасности и срочной тревоги сохраняется.

- **Потеря из виду.** Стражник прекращает движение по боевому маршруту. Если остались время и допустимое расстояние, он может проверить до трёх доступных мест в радиусе 75 от последней лично виденной позиции. Точки выбираются по навигационной сетке с учётом препятствий, обзора и границ погони. Расположение скрытого монстра не обновляется. При лично видимой гибели противника поиски не начинаются. Гибель вне поля зрения не даёт такого знания.

- **Поиск.** На одного стражника приходится одна область и до 12 секунд активной проверки. Завершение, прерывание более важным делом, устаревание сведений и недоступность пути различаются в памяти. Повторное наблюдение того же противника завершает поиск и возвращает стражника к оценке боя. Пока поиск активен, прежняя погоня не обновляется. После 2 секунд без наблюдения и при отсутствии активного поиска ограничения прежнего боя снимаются. При общей тревоге одиночный стражник не начинает добровольный поиск без спутников.

- **Возврат.** Вначале рассматриваются актуальные задачи, включая помощь. Без них при NORMAL возобновляется обычный патруль или дежурство, при SUSPICION усиленный патруль, при ALARM оборона территории. Окончание поиска само по себе не подтверждает гибель врага и не снимает общую тревогу. [Вооружённые гражданские](civilian_armament.md#вооружённые-гражданские-в-групповом-бою) не получают задачу поиска.

**Проверено без графики, Godot 4.7.2.** [Сценарий 3.5](../tests/combat_resolution_validation.gd) прошёл 30/30. Щитоносец начинает сближение после долгого наблюдения на расстоянии 225, когда зомби входит на 180. Проверены смена противника, одновременные контакты, помощь после остановки, повторное обнаружение, видимая и скрытая гибель, выстрел с места, самостоятельная защита и возврат к лидеру. Вместе с проверками погони, отхода, вариантов стражи, выбора и распределения целей, вооружённых гражданских и удержания позиции прошли 255/255. Импорт, штатный запуск игры на 300 кадров, меню и Миссия №1 завершились с кодом 0. Остались диагностики сертификатов и навигационной сетки, в коротком запуске меню и проверке отхода движок сообщил о ресурсах при выходе.

Отдельный [старый сценарий стражи](../tests/guard_ai_validation.gd) завершился с четырьмя провалами и обращением к пустому списку зомби. Три ожидания по прежним очкам тревоги и ошибка списка воспроизведены и при отключённой местной оценке. В изолированной проверке спутника с поддержкой стражи оценка сил была благоприятной, контакт и входящий удар сохранялись, сценарий ожидал паники. Нужна ручная оценка переходов от боя к патрулю и частоты повторных погонь в большой схватке. Нагрузка при 200–500 жителях не проверялась.

## 5. Nine conceptual guard states — CONFIRMED DESIGN

| State | Responsibility |
|---|---|
| `PATROL` | Ordinary patrol on established routes |
| `ALERT_PATROL` | Intensified or alert territorial patrol |
| `INVESTIGATE` | Inspect a reported suspicious area |
| `SEARCH` | Limited search around a lost enemy's last known location |
| `COMBAT` | Direct engagement with a known threat |
| `RETREAT` | Reach a safer position |
| `ASSIST` | Travel to or respond to an allied guard's request |
| `GROUP_PATROL` | Temporarily coordinated movement between independent guard-led patrols |
| `RAISE_ALARM` | Reach and activate the village alarm mechanism |

These are conceptual responsibilities, not a mandated flat enum or nine new scripts. A hierarchical or compositional implementation is permitted. Keep **guard AI state, village alert level, current task, civilian group membership, and temporary guard-to-guard alliance** separate.

For example, a guard may be in COMBAT while the village is at ALARM, still lead civilian companions, and remember an interrupted GROUP_PATROL task. One guard with civilian followers is not by itself GROUP_PATROL: that state specifically concerns cooperation between independent guard-led patrols. Waiting for a companion can be a movement phase and is not a mandatory tenth main state.

## 6. Task memory, priorities, and transitions — CONFIRMED DESIGN

### 6.1 Relevant bounded memory

Maintain a small bounded collection of currently relevant tasks. The earlier illustrative capacity of 3–5 is **not** a finalized limit. Tasks can include report investigation, lost-target search, assistance, reaching the bell, return to patrol, and continuation of an interrupted joint operation.

Store or conceptually represent task type/goal, incident identity, information source/credibility, last-known location/area, information age, known severity, status, and valid interruption/resumption information. Report observation time must remain distinguishable from receipt time. The exact data schema is an implementation choice, not a newly prescribed class architecture.

### 6.2 Lifecycle rules

| Event / condition | Task transition and required meaning |
|---|---|
| Relevant new objective accepted | Add as pending or activate if context justifies it; reconcile duplicates first |
| Pending task selected | Active; check knowledge, route feasibility and priorities |
| Justified higher-priority activity | Current task becomes interrupted if still relevant; retain only valid continuation context |
| Interruption ends | Reevaluate all relevant tasks; resume/select only if justified, never blindly replay an obsolete action |
| Goal achieved | Completed; record what was actually achieved, not an assumed enemy death |
| Goal unnecessary/obsolete or information too old | Cancel/remove; a bell already activated invalidates a duplicate alarm objective |
| Objective cannot be reached or carried out | Infeasible/remove from active work; do not mark the underlying threat eliminated |
| Completed, irrelevant, unnecessary, expired, or infeasible task | Remove from the relevant bounded collection as appropriate |

Task status vocabulary is pending, active, interrupted, completed, canceled, and infeasible. Finishing a search/investigation or ending cooperation is not equivalent to resolving its underlying incident. Information may become obsolete even while the remembered enemy remains alive.

### 6.3 Contextual priorities

Direct imminent danger calls for immediate self-preservation/defense decisions. Necessary engagement/retreat overrides ordinary investigation or patrol. Credible urgent assistance may outweigh routine investigation; investigation/search outweigh uneventful patrol. Patrol is the baseline when no more important task remains.

There is **no** universal ordering that always selects the bell over assistance or assistance over the bell. Compare urgency, distance, accessible routes, risk, available companions, and consequences of delay. An assistance request is not an order overriding a peer's judgment or current group obligations (§10).

Prevent oscillation between similar tasks using commitment, appropriate reevaluation rules and cooldowns, while retaining responsive emergency reactions. Exact durations and thresholds are deferred. Repeated unchanged messages do not inflate urgency, make old observations fresh, or indefinitely retain tasks (§7).

## 7. Local communication and assistance — CONFIRMED DESIGN

### 7.1 Report meaning and provenance

Communication must be local, physical or audible. A warning can convey approximate danger area, approximate known enemy count/scale, observation time, whether personally witnessed or reported, original source, original incident identity, and an assistance request if any. Precision cannot exceed what the source plausibly knows. Information may be uncertain or stale.

**One retransmission:** an eyewitness A warns guard B; B may retransmit that firsthand information once to C. C must not continue forwarding the inherited warning unless C personally reconfirms the threat. Retain original provenance, observation time and incident identity; B's delivery is not a new sighting. Personal reconfirmation provides genuinely new firsthand evidence, not permission to relabel unchanged hearsay. Prevent loops and duplicate circulation.

### 7.2 Assistance requests

Distinguish an ordinary warning from a specific urgent request for help. A guard can call while moving, fighting, or retreating; no mandatory prolonged shout animation is required.

When seeking support, prefer available guards; already prepared civilian companions may also contribute. Do not deliberately recruit random unprepared civilians straight into suicidal combat. Recipients independently judge risk and feasibility. They may engage directly, cover withdrawal, protect a flank, or decline when intervention is too dangerous. Equal guards do not issue unconditional orders to each other.

### 7.3 Reconciliation, repetition, and local coordination

Reconcile observations plausibly describing one incident with its existing incident/task, rather than generating unlimited tasks. Nearby but clearly independent incidents stay distinct; geographic proximity alone is not enough to merge them.

Repeating the same assistance request without new information must not automatically increase priority. Only material changes such as additional enemies, escalation, a changed location, or changed danger justify revised urgency. Repetition does not reset the original observation age or constitute firsthand reconfirmation.

A responding guard may locally tell nearby guards that assistance is on the way. They may use this when judging whether additional response is necessary. This acknowledgement is neither instant village-wide knowledge nor evidence the enemy has been defeated, and cannot bypass the inherited warning's retransmission limit. Guards outside communication/perception range do not automatically learn the response decision.

## 8. Civilian safety, recruitment, and follower agency — CONFIRMED DESIGN

At ALARM, peasants and artisans respond individually: some prefer home/workshop, others church or gathering areas. These are variable preferences, not mandatory destinations for every civilian. A civilian moving toward safety may be invited into a guard group upon encountering a guard.

At gathering sites without leadership, civilians generally wait for defenders rather than spontaneously forming an organized militia. Immediate danger can still cause flight or hiding.

Guards **actively recruit** by local encounter; proximity does not automatically absorb civilians. Acceptance/refusal depends on proximity, courage, temperament, perceived risk and context. A group has **one guard leader and up to two civilian followers**. An NPC belongs to at most one active patrol group.

The guard leads tactical movement and decisions, but followers navigate individually and retain survival behavior. They are not rigidly attached to the leader's position. Depending on circumstances they may support a manageable fight, act cautiously in uncertainty, protect themselves/nearby allies, retreat from serious danger, or flee independently in extreme circumstances. Combat participation is flexible, neither always aggressive nor always passive. Civilians must not pursue distant enemies as independent monster hunters.

A guard's presence increases courage/willingness to resist without removing temperament; departure or loss may reduce confidence. Neither leadership nor group membership permits magical position tracking.

**Уточнение для мест сбора 04.11.2026:** ожидание защитников включает чередование пауз и короткой ходьбы внутри доступной территории. При лично замеченной или достоверно сообщённой большой группе монстров гражданский хранит личную память опасного места и после немедленного бегства предпочитает доступный дом; ремесленник также может выбрать свою мастерскую. Повтор старого сообщения не делает сведения свежими, удалённые NPC не получают память автоматически, краткая тишина не доказывает безопасность прежнего места. Число противников, область, срок памяти и темп занятий — начальные параметры реализации, а не окончательный баланс.

**Уточнение реализации 09.11.2026:** без личного сообщения о большой угрозе свободные гражданские при `ALARM` преимущественно направляются к церкви/на площадь; меньшая доля выбирает подход к своему дому (крестьяне и столяр) либо к закрытой мастерской (остальные ремесленники) и переходит к [поиску укрытия `S`](village_alert.md#выбор-безопасного-убежища). Таверна больше не назначается местом тревожного сбора. Доступность проверяется по реальному месту в зоне, а не по координате маркера; отсутствие места не возвращает мирный маршрут. При известной большой угрозе действует прежний приоритет частного укрытия.

**Церковный колокол в Миссии №1.** Если «Тревогу» первым поднял священник из церкви, обычные стражники идут обследовать наружные подходы к ней. По пути они приглашают подходящих видимых гражданских по обычным правилам, до двух в группу. Стражник выбирает до трёх ближайших доступных точек осмотра, оставляет проём свободным и после осмотра возвращается к задачам текущего уровня со своими спутниками. Ближний бой и тактический отход имеют приоритет. Звон указывает цель осмотра. Координаты монстров по-прежнему требуют местного наблюдения или сообщения. При организованной обороне приоритет переходит к сбору гарнизона.

## 9. Вооружение гражданских и участие в бою

**История.** Выдача с вероятностью 60% и общим профилем на профессию описывает раннюю версию. Прежний механизм сохраняется у конфигураций без нового каталога.

**Реализовано в Миссии №1.** После успешного вступления каждый подходящий безоружный гражданский мгновенно получает оружие. Приглашение, согласие и членство регулирует действующий ИИ. Повторное вступление, смена лидера и распад группы сохраняют оружие. Дополнительные источники — запертое укрытие и физическое прибытие в церковную оборону. Оружие влияет на локальную инициативу и тактику при сохранении индивидуального отхода и паники. [Спецификация и приёмка](civilian_armament.md).

## 10. Cohesion, separation, and follower recovery — CONFIRMED DESIGN

### 10.1 Ordinary straggling

When a follower falls behind during regular movement, the guard normally stops and waits; other followers stay with the guard if possible. The straggler attempts to catch up by an accessible route. Waiting is bounded. If reunion fails, the guard reevaluates and may resume an important task; the guard normally does not hunt for every delayed follower. Direct danger can interrupt waiting.

### 10.2 Independent flight and lost contact

A civilian deliberately fleeing from fear differs from an ordinary straggler. The guard need not abandon the rest of the group to chase the fleeing civilian. Return is conditional on safety, courage, proximity and former leader availability; it is not automatic. Membership may be temporarily reserved while reunion remains plausible. When separation genuinely becomes final, the slot opens to another recruit.

A follower who loses contact with a living leader can remember the last genuinely known location/direction, attempt a plausible reunion, and eventually give up when reunion is unrealistic. Do not provide perpetual knowledge of the living leader's current coordinates.

### 10.3 Leader death

Knowledge of death must come from plausible observation/communication. Once aware, followers reevaluate and may seek another nearby guard with room, using a physically accessible route. No teleportation, instantaneous cross-map reassignment, or omniscient discovery of leader death. If no suitable leader is available, resume individual safety/alarm behavior.

### 10.4 Assistance with a missing follower

A guard responding to an ally's request should bring **all members of the current group**. If a follower is temporarily behind, primarily use bounded waiting. If reunion cannot happen in time, the guard may refuse the request; the guard must not deliberately abandon a still-current follower merely to arrive faster.

If membership genuinely ends under the separation rules, reevaluate assistance with the actual remaining group. Do not arbitrarily end membership just to evade this obligation. This rule does not prohibit immediate self-defense or forced retreat under direct danger. General permission to reevaluate after waiting is not permission to leave an active follower behind for faster assistance.

## 11. Temporary cooperation between guard patrols — CONFIRMED DESIGN

### 11.1 Purpose, equality, and scope

During ALARM, independent guard patrols may temporarily cooperate because of known threats or a shared local objective: checking a dangerous area, patrolling a common local sector, protecting civilians, covering withdrawal, or supporting an encounter.

Guards remain peers, with no permanent commander. Each controls their own civilian followers (up to two; recruitment is optional), and retains tactical judgment. Do not merge followers into one centrally controlled group. Cooperation does not grant shared omniscient knowledge.

### 11.2 Actual agreement on dynamic common points

The confirmed model is **a shared objective with dynamically selected and mutually agreed navigation points**. After exchanging locally available information, guards jointly select an accessible next point serving that objective. Consider known incidents/reports, relevance to the shared goal, accessibility for each patrol, observation opportunities, territorial responsibility, safety and obstacles.

The point is agreed only after actual local communication. Independently running identical rules is insufficient when guards possess different knowledge. Equally appropriate alternatives require a consistent tie-break so an agreement is reached; the precise tie-break algorithm remains an implementation choice, not a permanent leader appointment.

These are dynamically chosen points, not markers permanently preplaced solely for joint patrols. Each guard follows individual navigation to the agreed point with their own companions. A point unreachable for a participating patrol is not a valid common destination.

### 11.3 Waiting and combat interruption

An early patrol may wait at an appropriate accessible position for a limited time while continuing to observe. If the other remains absent, reevaluate the shared task: continue independent work or a safe part of the original task if justified. Do not endlessly search for the other patrol. Ordinary delay does not automatically dissolve the alliance.

A discovered threat can interrupt common movement. Each guard evaluates it independently. The other guard may assist if informed or directly aware and intervention makes sense. After the encounter, reevaluate the original objective and resume if still relevant/feasible. A brief fight or ordinary delay does not automatically terminate cooperation.

### 11.4 Outcomes, separation, and renewed meetings

Keep these meanings distinct:

| Outcome | Meaning |
|---|---|
| Completed | The agreed goal was actually achieved |
| Interrupted | A more urgent event temporarily took precedence; continuation may remain relevant |
| Canceled | The common goal is unnecessary or obsolete |
| Infeasible | The task cannot be completed safely or accessibly |
| Cooperation ended | Patrols separated; the original task/incident may remain unresolved |

Separation can follow completion, cooperation no longer helping, expired waiting for a missing ally, a higher-priority obligation, inaccessible/excessively dangerous continuation, or obsolete information/objective. Ending cooperation does not falsely complete its incident.

After separation each patrol reevaluates its relevant tasks and territorial duties; return requires ordinary movement. A later meeting does **not** automatically recreate the alliance: a fresh valid reason and new local agreement are required. Avoid immediate repeated merge/split oscillation. ALARM territorial responsibilities persist throughout; cooperation is not an excuse to gather all five guards and leave every other sector undefended.

## 12. Priest boundary — CONFIRMED HIGH-LEVEL DESIGN

Священник — безоружный небоевой духовный лидер, а не тактический командир. Утверждённые правила морали, ограниченного сбора только самостоятельно пришедших гражданских и физического поднятия тревоги описаны в [каноническом дизайне ИИ священника](priest_ai_design.md). Мораль реализована и применяется к решениям о панике гражданских. Обычные стражники и личная охрана получают пространственное покрытие, сохраняя собственные решения о тактическом движении и бое.

При ORGANIZED_DEFENSE священник остаётся безоружным центром духовной и моральной поддержки, не командует стражей; его смерть не вызывает всеобщую панику. Утверждены два разных фиксированных для своих уровней радиуса морали (увеличение при ORGANIZED_DEFENSE), прохождение эффекта сквозь стены и около 10 секунд индивидуального остаточного действия. Численные радиусы и формула реализованы с временными значениями. `PriestRoutine` — уже реализованный мирный распорядок. Общая оборона подчиняется [58 решениям](organized_defense.md).

## 13. CURRENT IMPLEMENTATION and discrepancy register

**История реализации от 04.11.2026 и позднейшие уточнения.** Текущие пять маршрутов и десять обычных стражников описаны в [составе Миссии №1](village_simulation.md#население-и-сохранённые-системы). Подтверждённый дизайн разделов 2–12 сохранён. Первоначальный аудит описывал автоматический ALARM по очкам, гражданские реакции стражи и отсутствие сопровождения; эти ограничения заменены актуальным состоянием ниже.

| Компонент | Реализовано | Граница / ограничение |
|---|---|---|
| `scripts/guard_ai.gd` | Девять состояний, B2-оценка локальных врагов/союзников/состояния, задачи и прерывания, ограниченное преследование, динамический поиск, отступление, расследование, помощь/отказ и выбор колокола | Начальная эвристика прототипа, не окончательный баланс. Помощь — подход к событию либо известной точке отхода союзника, затем обычное локальное боевое решение; специальных формаций/дальнего прикрытия нет. |
| `scripts/guard_memory.gd` | Ограниченная память задач, источник/достоверность/исходное время/incident ID, pending/active/interrupted/completed/canceled/expired/infeasible, дедупликация и последние исходы | Incident ID основан на личности наблюдаемого противника; объединение разных неизвестных противников в один крупный инцидент не реализовано. |
| `scripts/guard_patrol.gd` | В Миссии №1 десять стражников, пять маршрутов, пост и физическая смена; при SUSPICION короче остановки наблюдения | Мирный учёт мест у поста остаётся прежним общим служебным механизмом и не используется как источник тактического знания. ALARM использует динамические точки территории своего маршрута. |
| `scripts/village_defense.gd` | Миссионные часы, локальные физические запросы, проверка видимости/доступности, динамические точки, местная доставка и физический колокол на обеих картах | Инициализация не является общим трекером угроз. Нет координат при ALARM. При произвольной плотности неподвижных тел возможен затор; неудачная навигация завершается как infeasible, не как достижение цели. |
| `scripts/village_alert.gd` | Подтверждение у стражи сразу включает SUSPICION, колокол включает ALARM, отдельная шкала включает ORGANIZED_DEFENSE | Глобальное затухание отключено. Совместимые поля сохранены. Реестр тел и решения дедуплицируются на миссию. Первичные прохождения пользователем подтверждены. Специальные поведенческие сценарии описаны ниже. |
| `scripts/villager_local_warning.gd`, `villager_threat_detection.gd`, `villager_threat_reaction.gd` | Прежние гражданские реакции сохранены; зрение использует локальный физический запрос. Предупреждение гражданского даёт GuardAI происхождение настоящего наблюдения. Стража использует одну наследованную ретрансляцию, запросы помощи и местные подтверждения ответа | Гражданские получатели сохраняют прежнюю однопереходную реакцию. Подтверждение ответа не является наблюдением и не ретранслируется. Соглашение патрулей не обходит предел ретрансляции. |
| `scripts/civilian_escort.gd` | Приглашение/отказ, два спутника, один лидер, индивидуальная навигация, паника/условное возвращение, резервирование места, распад связи и местный поиск замены лидера, местная деятельность и личная память опасных мест при ALARM | У места сбора без лидера не возникает организованное ополчение. Нет удалённого знания смерти лидера. |
| Оружие спутников | После принятия в группу действует гарантированная выдача через `CivilianEscort.arm_from()`. `armed`, `weapon` и `weapon_source` описывают результат первого события. | Профиль читается из [каталога](civilian_armament.md#каталог-и-вероятности). |
| Временные союзы | Местное предложение/принятие общей динамической точки, проверка маршрута каждого патруля/спутника, задача GROUP_PATROL, прерывание, ограниченное ожидание и отдельное окончание связи, запрет повтора по прежнему основанию | Один союз пары патрулей на стражника; центрального командира нет. Точка имеет допустимый радиус встречи для двух физических тел. Многосторонние союзы и специализированное фланкирование остаются расширениями. |
| `scripts/villager.gd`, `scripts/zombie.gd` | Подключение перед мирным циклом; личные циклы атаки; соседние защитники участвуют своими атаками; ушедшие/удалённые противники очищаются из контакта стражи | Боевые характеристики/заражение не перебалансированы; нет нового инвентаря, спецэффектов и строя. |
| Священник | Мирный PriestRoutine, физическая попытка поднять тревогу при серьёзной лично замеченной угрозе и локальный сбор в ALARM | Внешняя оборона направляет безоружного священника к церкви. Его мораль действует в отдельном радиусе и прекращается при гибели или обращении. Оборона продолжается. |

Инициализация выполняется из `scripts/test_map.gd` для обеих миссий. При отсутствии авторских узлов создаются `VillageDefense`, `GuardAI` и `CivilianEscort`; заранее добавленные одноимённые компоненты используют свои Inspector-настройки. Сцены, геометрия, navmesh, население и боевые характеристики не переписывались. Пауза и остановка миссии наследуются от её process mode. Параметры, проверки и ручная приёмка — [Технические сведения, §9.12](archive/village_ai.md#912-тактическая-стража-и-сопровождение).

В Миссии №1 соседний защитник может участвовать в контакте и наносить урон, пока зомби бьёт по своей текущей цели. Для каждого защитника отдельно проверяются [дальность и отсутствие преград](combat_implementation.md#ближний-контакт). Отход дополнительного защитника не прерывает основной бой. После гибели цели зомби может переключиться на этого защитника и начинает новый замах с учётом [готовности оружия](combat_implementation.md#личный-цикл-атаки). [Поддержка и паника вооружённых гражданских](civilian_armament.md#боевой-ии-и-снаряды).

**Исправления по видео 04.11.2026:** плотный контакт не отменяется каждой переоценкой отступления и не откладывает таймер удара. Удалённые спутники очищаются по индексу, ожидание сохраняет патрульную цель, скорость группы учитывает спутников. Подход к кандидату остаётся местным и территориальным; приглашение не гарантирует согласие. Мирное безопасное ожидание при ALARM использует отдельные доступные места, не одну координату маркера. На этом этапе подозрение начинало затухать через 90 с. Сейчас общий уровень сохраняется до исхода миссии. Новые регрессионные сценарии и ограничения — [Технические сведения, §9.13](village_alert.md#913-исправления-по-видеозаписям-и-отладчику-04112026).
## 14. Deferred decisions and unresolved ambiguities

Do not invent answers to these questions:

- Подробные формулы морали, дополнительное поведение и будущие способности священника. Его духовная роль и отсутствие военного командования уже утверждены.
- Баланс временных параметров реализованного [ORGANIZED_DEFENSE](organized_defense.md), настройка морали и будущая внутренняя оборона. Централизованное командование не предусмотрено.
- Будущий общий отбой. В MVP все глобальные уровни сохраняются до конца миссии.
- Numerical waiting, search, task expiry, commitment and cooldown durations; reaction tuning specific to future guards.
- Exact perception/communication/cohesion radii, pursuit limits, search-area sizes and movement distances.
- Exact bounded task-list capacity and retention/eviction tuning; 3–5 was illustrative.
- Исходные HP, урон и интервалы приведены в [Unit Balance v0.4](game_design.md#unit-balance-v04). Веса, множители и дальние профили утверждены в [спецификации вооружения](civilian_armament.md#боевые-профили). Настройки оценки угроз и окончательный баланс остаются открытыми.
- Advanced civilian mobilization and fortification; later monster races and advanced evolutions.

Открытые технические настройки включают согласование происшествий, представление достоверности задачи, согласование точек встречи и срок резервирования членства. Сохраняются ограничения на пересказы, давность наблюдения и возобновление союзов. При выдаче оружия повторное вступление сохраняет первый выбор по §9.

Use explicitly unset configurable parameters for future tuning (for example search duration, follower wait duration, allied-patrol wait duration, task expiry, pursuit limits, and task capacity). These names are illustrative placeholders, not existing Inspector exports or selected values. Apart from confirmed counts/probabilities and approximate search-point guidance, this record establishes no new numbers.

## 15. Behavioral acceptance matrix — future implementation criteria

These rows preserve the original design acceptance criteria. Automated contract and physical integration tests now cover the prototype; actual scope and limitations are recorded in §18 and TDD §9.12. A scenario row alone is not proof of a test pass.

| # | Situation | Expected behavior / acceptance evidence |
|---|---|---|
| 1 | NORMAL, no threat | Follow established route and physical post relief; no invented incident or group. |
| 2 | Suspicion during normal patrol | Heightened vigilance/intensified patrol while generally retaining territory/routes; assess local evidence. |
| 3 | Firsthand sighting of one zombie | Recognize with ordinary perception; B2 evaluates enemy, condition, terrain and support rather than blindly attack/flee. |
| 4 | Peasant report needing checking | Retain source, original age/location/reliability; investigate when appropriate; no automatic bell or live enemy tracking. |
| 5 | Manageable isolated threat resolved | May engage and defeat it; reevaluate wider evidence, with no mandatory bell activation. |
| 6 | Overwhelming threat | Choose accessible relative safety, assess support and physical alarm attempt; bell may be blocked/interrupted. |
| 7 | Visual contact lost | Stop live position updates; one temporary area around last genuine location, about 2–3 dynamic accessible points or fewer valid ones. |
| 8 | Search completed at NORMAL / SUSPICION / ALARM | Reevaluate urgent tasks first; otherwise ordinary patrol / intensified patrol / defensive territorial activity respectively. Completion does not prove death. |
| 9 | Several reports of same incident | Reconcile existing incident/task, preserve evidence provenance; no unbounded duplicate task growth. |
| 10 | Reports of independent nearby incidents | Keep incidents distinct despite proximity. |
| 11 | A eyewitness warns B, B warns C | Allow B's one retransmission; C cannot relay inherited report without personal reconfirmation; original age/source/incident survive. |
| 12 | Repeated assistance call, no new facts | No automatic priority increase or freshness reset. |
| 13 | Assistance call with new enemies/escalation/location | Update actual evidence and reevaluate urgency contextually. |
| 14 | Two guards hear same call | A responder may locally acknowledge response; peers consider it without global knowledge or assuming victory. |
| 15 | Bell versus helping an ally | Decide from urgency, distance, access, risk, companions and delay consequences; neither choice universally wins. |
| 16 | Вступление в ALARM и мгновенная выдача | Гарантированная выдача подходящему безоружному спутнику по §9. |
| 17 | Успешное вступление без выдачи | Исторический исход 40%. В Миссии №1 повторное вступление сохраняет уже полученное оружие. |
| 18 | Ordinary follower straggles | Guard normally waits bounded time; other follower stays, straggler catches up by accessible path; danger can interrupt. |
| 19 | Follower independently panics | No mandatory chase by leader; conditional possible reunion/reservation, eventual genuine separation frees slot. |
| 20 | Help request while follower missing | Bring all current members; wait within bounded rule and possibly refuse help instead of deliberately abandoning active follower. Immediate survival remains allowed. |
| 21 | Guard leader killed | Followers learn death plausibly, assess accessible nearby leader/capacity, move physically or resume independent safety. |
| 22 | Two patrols select a common point | Exchange local information and actually agree on dynamic objective-serving point accessible to both; consistent tie-break, no permanent commander. |
| 23 | One allied patrol arrives late | Other observes while waiting bounded time; reevaluates if absence persists, no endless ally hunt; ordinary delay alone need not dissolve alliance. |
| 24 | Joint patrol interrupted by combat | Separate tactical evaluations; help if aware/informed and sensible; preserve interrupted objective and resume only if relevant. |
| 25 | Joint goal completed | Record completion, separate if appropriate, reevaluate individual tasks/territories and move normally. |
| 26 | Patrols lose contact; waiting expires | Cooperation may end; unresolved common task may be infeasible/canceled/still relevant as evidence warrants, not falsely completed. |
| 27 | Former allies meet again | No automatic re-merge; fresh valid objective/reason and new local agreement required, with oscillation prevention. |
| 28 | Bell activates ALARM with unknown monster positions | Danger awareness without coordinates, enemy references or invented sighting; guards use existing local evidence. Score alone cannot substitute. |
| 29 | Alarmed civilian at leaderless gathering site | Generally waits for defenders; may flee/hide from immediate danger; no spontaneous organized militia. |
| 30 | Pending task expires or route proves infeasible | Remove/cancel/mark infeasible as appropriate without claiming underlying threat eliminated. |
| 31 | ORGANIZED_DEFENSE mobilization | Ранее безоружные живые необращённые крестьяне и ремесленники вооружаются сразу по прибытии к церкви; священник остаётся безоружным. Физический порядок обороны утверждён в [отдельной спецификации](organized_defense.md), внешняя реализация подключена. |
| 32 | Living leader lost behind obstacles | Follower uses last-known direction/location and accessible reunion attempt, eventually gives up; no magical coordinates. |
| 33 | Bell already raised while alarm task pending | Duplicate raise-alarm objective becomes unnecessary; reassess tasks without resolving unrelated threats. |
| 34 | Cooperation would pull every guard from other sectors | Consider actual local need and territorial duties; no automatic village-wide concentration. |

## 18. Проверки реализации и оставшиеся границы

Добавлены `tests/guard_ai_validation.gd` (контракты состояний, памяти, сообщений, групп и соглашений с привязкой к 52 пунктам задания) и `tests/guard_ai_world_validation.gd` (физическое расследование, подход/взаимодействие с колоколом, взаимный урон, непрозрачная стена, движение двух патрулей к согласованной точке, реальное боевое прерывание союза, 600 независимых решений вооружения и 180 игровых секунд ALARM всех 30 NPC). Часть контрактов непосредственно вызывает API; WORLD-сценарии проверяют подключение к реальным движению/бою. Это не ручная приёмка каждой комбинации условий.

Результаты, журналы и настройки первоначального прогона — TDD §9.12. Этот прогон покрывает раннюю стражу с её действовавшими на тот момент ограничениями. Оружейные профили и новые источники выдачи будут проверены по [сценариям вооружения](civilian_armament.md#будущая-приёмка). Долгое интерактивное прохождение с произвольной плотностью толпы ещё требует приёмки.

Актуальное уточнение реализации и проверок: [Технические сведения, §9.14](village_alert.md#914-сбор-спутников-после-колокола-распространённое-подозрение-и-жизнь-мест-сбора).

Последующее уточнение поведения очевидцев, местной передачи и проверок: [Технические сведения, §9.15](village_alert.md#915-крик-на-бегу-и-стойкое-укрытие-жителей).

Текущий приоритет поиска стражи и местный возврат участников после проверки района: [Технические сведения, §9.16](village_alert.md#916-свидетель-стража-местное-расследование-и-возврат-к-занятиям).

По актуальному уточнению очевидец выбирает `R` или `S` после бегства; первыми реакциями остаются F и редкое замешательство Z с переходом в F; отдельная остановка W отменена. Гонец выбирает доступного стражника по длине безопасного пути. Отклик закрепляет точку встречи, где стражник ждёт свидетеля. Уже известное предупреждение может привести к встрече, когда стражник снова свободен. При отсутствии местной помощи гонец проверяет один наружный подход к посту, если хватает времени на безопасный путь и ожидание. Если поиск сорвался, житель ищет укрытие. Группа начинает проверку места после личной встречи и приглашает доступную помощь по пути. [Технические сведения, §9.19](village_alert.md#919-выбор-реакции-очевидца)

Новое донесение направляется другому доступному стражнику, если ближайший уже идёт на расследование, осматривает район или принял тело в очередь на проверку. Если назначенный адресат занят к моменту местного контакта, гонец ищет другого. Для тела обычного стражника личное подтверждение даёт задачу колокола. Если исполнитель погиб до звона, новое личное обнаружение позволяет другому стражнику начать собственную попытку. Достоверное донесение ведёт к осмотру места.

### Уточнение 05.11.2026: роли и превосходящая угроза

Гражданские реакции не исполняются на NPC с активным GuardAI, включая повторное распознавание из общего цикла движения. Стражник самостоятельно оценивает местную угрозу; при превосходстве противника физический колокол с безопасным подходом имеет приоритет над новым преследованием после короткого отхода. В местном расследовании эскалация немедленно освобождает гражданских спутников для собственных реакций и домашнего укрытия. Другой стражник сохраняет самостоятельные решения и локальные знания.

Договорённость о встрече ещё не является передачей свидетеля в группу. Для передачи нужен видимый контакт в `witness_contact_radius` (новый предварительный default 24); радиус обычного приглашения остаётся 60. Резервный пост — известное место, но не обещание свободного дежурного при боевом прерывании смены. Детали, ограничения и фактическая проверка — [Технические сведения, §9.20](village_alert.md#920-разделение-ролей-и-переходы-после-опасности).

### Уточнение помощи спутников в бою — 05.11.2026

Спутник с видимым лидером помогает против лично распознанного и видимого противника уже в состоянии COMBAT стражника, без ожидания физического столкновения лидера. Вооружённый спутник сближается с врагом в пределах половины contact_radius от лидера (75 по умолчанию), безоружный — только в пределах follow_distance (24). В [местном групповом бою](civilian_armament.md#вооружённые-гражданские-в-групповом-бою) вооружённый спутник может встретить нападение на себя или соседа ещё до COMBAT. Сохраняются оценка превосходящей угрозы, индивидуальная паника и запрет дальней самостоятельной погони.

Стражник и помогающий спутник используют [общий локальный маршрут](combat_implementation.md#локальный-маршрут-ближнего-боя) к видимой цели. Если прямой путь занят, боец может обойти союзника сбоку и продолжить погоню. При смене цели обычная стража ближнего боя проверяет путь к выбранному кандидату до переключения. Ожидание первого расчёта обхода сохраняет текущую цель. Стражник ограничивает обход радиусом преследования, спутник — зоной помощи лидеру с допуском на дистанцию удара.

При [выборе противника](combat_implementation.md#выбор-противника-и-взаимопомощь) непосредственная угроза себе важнее перехвата. При прочих равных стражник продолжает начатую помощь. Новая цель при перехвате не продлевает погоню. В контакте стражник не бросает противника ради отдалённой схватки.

При [распределении противников](combat_implementation.md#распределение-противников-в-групповом-бою) стражник ближнего боя на тактическом обновлении может выбрать свободного зомби поблизости. Для смены нужен прямой подход в исходных границах погони. Действует общая пауза между переключениями. Для арбалетчика действуют [правила стрельбы с места](#арбалетчик-миссии-1).

При массовом сближении стражники распределяют тактические обновления по физическим шагам. Повторная доставка одного донесения учитывает исходного наблюдателя и время. Каждый стражник передаёт до двух донесений за обновление с приоритетом запросов помощи и сохраняет одну разрешённую ретрансляцию. При сближении с выбранным противником и в боевом контакте видимость проверяется сразу. [Технические детали и замеры](combat_implementation.md#нагрузка-при-массовом-сближении).

Победа сама по себе не распускает патрульную группу при ALARM: участники сохраняют членство и продолжают задачи лидера, включая поиск и патруль. Исключение прежнего согласованного сценария — временная группа расследования до колокола: после проверки района участники возвращаются к обычным занятиям. Роспуск при превосходящей угрозе и потеря лидера остаются отдельными основаниями.

Проверка этого уточнения ограничена импортом и коротким запуском; игровые сценарии не запускались. Скриншот не позволяет установить членство и вооружение каждого стоящего NPC. Реальную помощь, доступность подходов в толпе и продолжение патруля необходимо проверить вручную.

## Уточнение патрулей и докладов — 06.11.2026

Донесение о монстре или теле разрешает стражнику покинуть пост без сменщика. Докладчик выбирает ближайшего доступного видимого стражника по длине безопасного пути. Добавлен дорожный WestCircuit для запада и северо-запада. Каждый стражник после круга переходит к следующему маршруту, с сохранением обычных смен и приоритета срочных задач. Прежние описания закреплённых маршрутов относятся к истории реализации. Подробности и границы проверки — [Технические сведения](village_alert.md#уточнение-патрулей-и-докладов--06112026).

## Отдельная охрана священника — 07.11.2026

Роль priest_guard не относится к обычной страже этого документа. Два охранника не получают GuardAI, не принимают доклады, не расследуют, не набирают спутников, не занимают пост и не вступают в союзы стражи. Их приоритет — подзащитный; бегство и гражданские реакции исключены. Согласованные переходы, боевой радиус и правила после гибели священника описаны в [симуляции деревни](village_simulation.md#охрана-священника--07112026).

## Интеграция ORGANIZED_DEFENSE — 08.11.2026

Автоматический четвёртый уровень теперь переводит обычную стражу на физический путь к церкви и внешнюю оборону. Личное восприятие/память и B2-оценка посильности сохраняются. Непосредственный бой, помощь сопровождаемому и индивидуальное завершение его доставки имеют собственные проверки; старые патрульные задачи ALARM не отменяют церковную цель. В трёх действующих секторах стража удерживает позиции, допускает короткий перехват и соседнюю помощь по местному числу противников без массового преследования. Выбор участка помощи отделён от выбора боевой цели. При тяжёлых потерях действует отдельная переброска на ослабленный фланг по правилам ORGANIZED_DEFENSE.

Уточнение 09.11.2026: при падении численности сформированного фланга ниже 30% свободная обычная стража, как и другие защитники, может получить постоянное место на нём даже с противоположного фланга. Боец в столкновении остаётся на месте, исходный фланг сохраняет не менее половины прежней численности. Подробности — [ORGANIZED_DEFENSE](archive/organized_defense.md#три-направления-у-церкви--09112026).

## Различия в поведении вариантов стражника

**Реализовано, подэтап 3.3.2.** В местном бою снаружи обычная стража уточняет выбор на тактическом обновлении. [Самозащита и помощь атакованному соседу](combat_implementation.md#выбор-противника-и-взаимопомощь) имеют приоритет. Для ближнего боя действуют [проверка подхода и защита от частых переключений](combat_implementation.md#распределение-противников-в-групповом-бою).

- **Мечник** охотнее встречает свободного зомби, пока союзник занимается первым. Свободный противник может быть дальше занятого на две дальности удара в пределах общего локального подхода.
- **Мечник со щитом** при распределении выбирает свободную цель в пределах 75 единиц и не дальше прежней. Даже в одиночку он может сменить дальнюю погоню на встречу свободного зомби в этом радиусе, если тот ближе хотя бы на одну дальность удара. Когда других целей нет, он продолжает сближение. Прежний предел погони и перехвата составляет 80% обычного.
- **Копейщик** при выборе цели вычитает 25 единиц из расстояния до противника в контакте с видимым союзником. Если союзник уже занимается таким противником, при распределении копейщик переключится только на свободного зомби хотя бы на 25 единиц ближе. Если союзник лишь идёт к цели, действует общий допуск в одну дальность удара.
- **Арбалетчик** сохраняет удобную позицию, если может [продолжить стрельбу](#арбалетчик-миссии-1) по другому противнику.

Гарнизон и подкрепление используют общие варианты и характеристики. У подкрепления и организованной обороны сохраняются собственные правила выбора противника. Священник сохраняет духовную роль, а охранник священника использует отдельный `PriestGuard`. [Правила обороны](organized_defense.md)

**Проверено без графики, Godot 4.7.2.** [Сценарий 3.3.2](../tests/guard_variant_behavior_validation.gd) прошёл 37/37. В одной расстановке союзник уже бил зомби на расстоянии 60 от стражника, а свободный зомби находился на расстоянии 90. Мечник перехватил свободного, мечник со щитом и копейщик вступили в бой с первым. Проверены также одиночный перехват со щитом, приоритет самозащиты копейщика, смена цели арбалетчика без шага и повторное сближение, когда обе цели вне дальности. Вместе с оценкой обстановки, взаимопомощью, распределением, погоней, групповым боем и проверкой арбалетчика прошли 262/262. Главное меню и Миссия №1 запустились. Вручную остаётся оценить, насколько хорошо различимы варианты в затяжной смешанной схватке. Нагрузка при 200–500 жителях не измерялась.

## Арбалетчик Миссии №1

В обычном бою арбалетчик сближается с лично распознанным противником в пределах правил погони. При первой доступной позиции в пределах 200 он останавливается, поворачивается к цели и стреляет, когда готов. Безопасную позицию можно удерживать после истечения разрешённого времени погони. Если цель вышла из дальности и распознано несколько противников, стоящий арбалетчик перед началом погони ждёт ближайшего тактического обновления. Когда разрешена смена цели, он проверяет, по кому можно стрелять с места. При равной срочности выбирает ближайшего в пределах выстрела. Если таких целей нет, продолжает сближение с прежней. Смена цели сохраняет перезарядку, полёт уже выпущенного болта и исходные ограничения погони. При одной видимой цели стоящий в бою арбалетчик также ждёт ближайшего решения, если враг вышел за предел выстрела не дальше допуска прибытия (4 единицы). В этой полосе выстрел невозможен. Если противник вернулся в дальность, можно стрелять с места. При устойчивом выходе возобновляется разрешённое сближение. [Удержание позиции](combat_implementation.md#удержание-удобной-боевой-позиции). Предпочтительные 150 единиц используются при выборе точки отхода.

Отход начинается при распознанной угрозе в пределах 60 единиц. Поиск прикрытия предпочитает пригодную позицию в 35 единицах за стражником ближнего боя относительно угрозы. Арбалетчик ищет союзников в пределах 150 единиц. При выборе учитываются известные позиции остальных монстров, преграды и границы текущего задания. Союзники продолжают выполнять свои задачи. Для выстрела после разворота снова нужна прямая видимость внутри сектора обзора. Временная потеря видимости сохраняет последнюю наблюдавшуюся позицию и бюджет.

Вариант B использует общий бюджет пути на бой и паузу 4 с между попытками отхода. При отсутствии подходящей точки арбалетчик продолжает огонь с места. Тревога, общий отход при превосходящей угрозе и распоряжения строя используют прежний порядок приоритетов. В прямом контакте доступен ограниченный отход с тем же бюджетом. Если уйти не удаётся, арбалетчик применяет ближний профиль. Риск заражения сохраняется до выхода из досягаемости. [Числа и роль](game_design.md#unit-balance-v04) · [Параметры и реализация](combat_implementation.md#дальний-бой-и-ограниченный-отход-арбалетчика).
