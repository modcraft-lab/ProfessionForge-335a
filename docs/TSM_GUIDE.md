# Інтеграція з TradeSkillMaster (TSM 4 та TSM 2.8.3) для WoW 3.3.5a

> [← README](../README.md) · [Посібник користувача](USER_GUIDE.md) · [Рядки груп TSM 2.8.3](TSM_GROUPS.md) · [Безпека](SECURITY.md)

`ProfessionForge` читає ринкові ціни з **TSM 4**, **TSM 2.8.3** або **Auctionator** через їхні відкриті функції (`pcall`). Код сторонніх аддонів не копіюється; без них аддон працює на цінах торговців і базовій оцінці.

---

## 1. Порівняння TSM 4, TSM 2.8.3 та Auctionator на 3.3.5a

| Критерій | TSM 4 _(бекпорт 4.14.x)_ | TSM 2.8.3 _(класичний WotLK)_ | Auctionator | Без аддона |
| :--- | :--- | :--- | :--- | :--- |
| **Що читає `ProfessionForge`** | `TSM_API` (`dbmarket → dbminbuyout → dbhistorical`) + час скану `TSM_AuctionDB` | `TSMAPI` (`DBMarket → DBMinBuyout → DBHistorical`) + `lastCompleteScanTime` | `Atr_GetAuctionBuyout` | Торговці + власний крафт + базова оцінка |
| **Імпорт груп і операцій** | Групи, предмети й операції імпортуються **одним рядком** | Групи текстом (`group:...,id`), **операції створюються вручну** | Немає | Не потрібно |
| **Плюси** | Сучасний інтерфейс аукціону, швидкий імпорт готових пресетів, зручні `Обзор` / `Аукцион` / `Снайпер` | Менше RAM, нативний під 3.3.5a, класичний модуль `Destroying` (профіт розчаклування в тултипі), `AuctionDB → Scan Selected Groups` | Мінімальне навантаження, один клік `Full Scan` | `0 МБ` додатково |
| **Мінуси** | Більше RAM; замінює вікно торговця *(для бейджа невивчених рецептів у стандартному вікні натисніть `Интерфейс WoW`)*; немає класичного модуля розчаклування TSM 2 | Довше первинне налаштування операцій руками; 10+ окремих модулів і застарілий UI | Немає груп, снайпера й налаштувань продажу | План `По рынку` без реальних цін Warmane |
| **Кому підійде** | Хочете швидко імпортувати готові групи + операції 3 рядками | Звикли до TSM 2.8.3 або потрібен його модуль розчаклування | Потрібні лише ціни в `ProfessionForge` | Прокачка за `Wowhead` / `+ Рыбалка` / `Из запасов` |

> Просіювання руди та подрібнення трав із порівнянням цін показує сам `ProfessionForge` у тултипах реагентів, незалежно від версії TSM.

---

## 2. Структура пресетів (1 631 предмет, 0 дублів, 0 BoP)

У TSM один предмет може належати лише одній групі, тому базу розділено на два непересічні дерева (виключено персональні `BoP` предмети та 59 дешевих товарів постійних торговців):

- **`Професії Реагенти` (680 предметів, 53 підгрупи):** згруповані за типом матеріалу → доповненням (`Класика / Запределля / Нордскол`) — покриває всі 11 професій (`Руда`, `Злитки`, `Каміння`, `Самоцвіти`, `Трави`, `Шкіра і луска`, `Тканина і павутина`, `Зачарування` з пергаментами й заготовками жезлів, `Стихії` з частицями й кристалізованими, `Начертання`, `Кулінарія`, `Напівфабрикати`, `Рідкісні і трофеї`).
- **`Професії Товари 80` (951 предмет, 23 підгрупи):** готові вироби 80-го рівня й квести спеціалізацій без жодного перетину з реагентами (`Алхімія`, `Ювелірка`, `Зачарування`, `Начертання`, `Кулінарія`, `Покращення і сумки`, `Злитки`).

---

## 3. Варіант A — Імпорт для TradeSkillMaster 4 (4.14.x backport)

### Порядок імпорту

1. Введіть `/tsm` → **`Группы`** (Groups) → **`Импорт`** (Import).
2. По черзі вставте **Рядок 1**, **Рядок 2** і за бажанням **Рядок 3**:
   - галочка **Включить операции (Include Operations)** має бути увімкнена;
   - якщо раніше створювали власні групи з цими ж предметами — увімкніть **Переместить уже сгруппированные предметы (Move Already Grouped Items)**.
3. Натисніть **Импорт** → **Подтвердить**.

### Операції всередині кодів TSM 4

| Модуль | Назва операції | Група | Параметри | Призначення |
| :--- | :--- | :--- | :--- | :--- |
| **Shopping (`Обзор`)** | `80% Market Помірний` | `Професії Реагенти` | Макс: `80% dbmarket`, показувати вище макс. | Закупка реагентів дешевше ринку (видно й дорожчі лоти для швидкої докупки) |
| **Warehousing** | `В банк` | `Професії Реагенти`, `Професії Товари 80` | Усі ліміти `0` | Перекласти всю групу в банк / із банку в один клік |
| **Sniper (`Снайпер`)** | `Снайпер 50% Market` | `Професії Реагенти`, `Професії Товари 80` | Нижче `50% dbmarket` | Викуп лотів удвічі дешевше ринку |
| **Auctioning (`Аукцион`)** | `Skinning_Normal` | `Професії Реагенти → Шкіра і луска` | Мін `105%`, Норм `130%`, Макс `200% dbmarket`; `10 × 20`, 48 год, undercut `1c`, repost `50s` | Продаж шкіри стаками по 20 |
| **Auctioning (`Аукцион`)** | `Товари 80 — Поштучно` | `Професії Товари 80` | Мін `max(95% dbmarket, 120% vendorsell)`, Норм `130%`, Макс `250% dbmarket`; `3 × 1`, 24 год, repost `1g` | Самоцвіти, сувої чар, символи, сумки, накладки поштучно |
| **Auctioning (`Аукцион`)** | `Товари 80 — Розхідники` | `Товари 80 → Алхімія`, `Кулінарія` | Мін `max(90% dbmarket, 120% vendorsell)`, Норм `125%`, Макс `200% dbmarket`; `5 × 5`, 24 год, repost `50s` | Настої, зілля, рейдова їжа пачками по 5 |
| **Shopping** _(резерв)_ | `40% Market Агресивний` / `110% Market М'який` | `Резервні операції` | Макс: `40% dbmarket` / `110% dbmarket` | Скупка під перепродаж / термінова докупка |
| **Auctioning** _(резерв)_ | `Skinning_High` / `Skinning_SuperCheap` | `Резервні операції` | `120/150/250%` (`5 × 20`) / `80/150/300%` (`10 × 20`) | Альтернативні профілі продажу сировини |

> **Чому на реагентах у вкладці `Аукцион` пише `Пропущено: нет операции`:** на корінь `Професії Реагенти` продаж навмисно не призначено (виняток — `Шкіра і луска`), щоб під час `Сканирование выставления` випадково не розпродати матеріали для прокачки. За потреби можна прив'язати операцію продажу до будь-якої окремої підгрупи в `/tsm → Группы → <підгрупа> → Операции`.

### Рядок 1 — `Професії Реагенти` (680 предметів, 53 підгрупи + 4 операції)

```text
nQDxm2vX9baCDVyCr7dRAOTo1YG8cilKvuuNV)pdVfsdsvTUl2MQwj)qo376R8ELT39O7URH2NmRPj8qfjfHSfifbE5HIesLn3yNUSBSrALazH4H)30Vo5J(LjKwLh5rEOQAM5)mZAUNLIes(3oN57VpNlD24zo9j(2FR)INE(t9m3x9JGV(KlJ3EYlG3CYZp5QtU2C4BG3e3e)r4nXBnzDCRVF33A0WNGZyctTdFJjxfVbU9KRo55XBn5QZ5)V1Z5W1QWnk)r4HxfV1KxeVzFFwW11pc(AtUcUJpyCZjxEYvN89QWxd3b3CYZJBHBJBgkmHvxZXn8)nElClFK95g(E4M44jxXxV8H1Esn1hbVUpkt(R9TO2IKMXWdqsKLU(pa)b4M47n5Q44jVaUj(dNC5yQ8zxf(DWBH)yFhdEZyDNsiGZgLYKK2MLljdllEsGjv8aKKnNlor9x7lUk99XD8nt8NKRogbR(RIVXKRG3yQEOWWGLHhmcoEWqsCsB9XWRHBo57ggvUcoo0XFR2hDCshE0OuSKaBsosCMI6L5mRifMvMLIexyRn7xXFTWKXBpzD824yCBCR5cdb)dHjrJJPxMZjPolilBwUKuk84rb50c50cMSY5sQ9XLadpcjE9rWRH7GBnzDFvRLolU0kQFe864M4pbV9KVdoEYvJJCthvqRq3P8YIh2pcjyg0faNHUrbyvXbnHGjYsMv5P6SmzbzztsKsRu7qikdllovUsJmlvw66JIVMVPfwqhgVUoULFlaCCCjAiIggu)44Bf234Y0s5DMCLjpVVP3spHWOu1h7ZNZVLFiFYlqtp2zYFJFDym6AnvHbNJQCwglljodjvCcPWYS5WC4jIIZW5jX)YSx31d4Y4wHhDz8M47I3a3kmGzTXssQe0WKujK4HJsPYYKKrwF4W2NB677APxrQmkSpjDwMSGSSK0CgL9AUGKFw2bjPZYKfKLnlxsggjR1Mv6Pwhnxs6eM2N0)6HoSDcZn2YhvftrJjkMcWhGKLKqKctOnKKkrw0MjkPsHh13X7B7HD3uGgpGhAbnLqRyqCawRy2SCjLg(1kUilvw6SmzLZpEkxCorCZBTZPIYWySSOT2n(vVhLKmlvwM4(taJZWZqINLaNVFq6ytdyA6CeG7u1pCBNYEDC8KV3K1JZLaUZGVAq(AssY4YiaaEuwHKApwrA2IvkPI16NvDGOmI4UIwJKoCZPu84tDGGML6ad1N5aJnjG2rX5uYqkemPLhEQGPeX5RcMYzPW8NFNukEArSNsWarCNCbZYn1F9V4dq)7XX4nd7SCzAHMpzq4OfbZzKrXzPQbNbCsCTKeOfu8Skwn8L5QlxluR87ACdFfa3jC(Tpde42KuzPtcGKS8SIJcEP8R727LF23IXQXDjzYcQ)67)(07xw5eU6hVTv77tcchDDcssskLU(R9fDjG2Yi)2NFejilBwUK0SS4XgRqPfzzYcYYH3jkddVtFV004UqdPKQbzwQS0zzYcYYsYOOzucJveN6kaR)i19CkW(1YbRb)ysqw2SCj5yzXZsKLmlvwP8ZkIht5LljjpR4jkcjdGyFLKbuVMKZsHX5ISGypPKBdBGjK0(McPs432kFR19Pzlvcn(zKmzbjjnurPKqw2SsvoLILfpl)BNCpxMBFRekttN7NiuOTqxIAGMVj9tAodjz6XgiEWRqc242MEjYsMLklDwMSGKCs8dcYkONQekApmLaOTmucqGB7hb8RB6pkc)L0A5GJ9PBqPalUgjhUwm3Cy)a0Seejitac3UnSelmbsBuUyTwBCjbmwwqw2K4U4wEARsgoQ0lvw6Km08aT1yJt(0wh(ab4eryar4odcditqLGoH49IeGsiA68qe1f6YuwcvcfAlmhxnJoWd08CQ0CtIgJLkwJXLeWZpgufwseafMlvJTKmRVj4BwG)LzIGNGibDcMiSsnEIimjyjOyiebpbbbRj2f6euNQtgVvLWPL0WTtRGSS4heIMZehFCU4LaLmUvgwdj9NSh6o8B04WX99YeVjPKBawSP6jp2uLCAuwYPrzjNgLLCB8gLsH)(M3HKnlxssww8KuPN6VF)SKSXQPF)HWCCVSjbSA5xMBi8dWBp5Y4nch)EBChFnvQ1HvrsPoEJkpG6JV)hA)5Yekj2MoxkMnqk)SemokJTcj1lkTcf1lkTYWQxP06i4yjWJqrVfQuX0I6hF)ouVLAMIPLnDUcrvH6cnfcjY5uxVsr3i1)Irk8mHQdWWtgccKM6hRTT4APN2V72jdWAIjxZf0o8sT)6UHMO2ie1p89ELRwAyAJVZ8viQkuxi005v8fO)(dqeMeGimM4Uqsd4xc)seLH9H9sf2hwASAkEwdJkbJJ5)Cf75UfTupnoMSPZBsuvOUqtHqH2cD1hUCsERfcN105Tjkkuw)W37jWTNyttN3Hiu)yTDXZ2tNTPZyIUmfSc5fkkuwOQqDHMcHclLMOuAYsPjlLMSuAYsPjtLgWz86hZ)Amt(UHV846Lfr)DHwQFBKDcFEpjWPT5ajlH49w9V9UO2TFlhJVA(pk0zsF735WB4pTFUy0JzHrs9(aWstTaGXluuOSqvHP58qOh)n91rlN2(XYDeeSe4jqB9eUxAeqcXRsiTHJKVuGA)(djAZ0WP9(SAB4CnP1)LVcWWsi(gPsB4OYp0thxZRpw7Jc)T((hCCyCy7Wh2q6K(XVpHOTqxMkwH8cffkl0LQgsnlrLX1059d0qxF0lrwYKCmsG)gdXK48Ns6xZQyCNo0)5LlUVIIbghoBFVCXpUGIZPpWTIZtZduCHstpwyOLckUmn7vX9NzfFU2VUFerEMozHQc1jc015uCRFk3lrKxOOqzH6cnfcfAl0LjVue8s(Yl5lxruis7cOec)bxJ89w(RgmFeIeKjOsqNGHG)lFeHHqQBta24x2qjz5AVKLRYswUklzCEHIc91((bs1ajthUCLsYIFxnLKZeuXWz0eppvfQl0uiuOTqxM(l2((enfcfAl0LPFJ5e5fkkuwOQWsPjkLMOuAkDC5JNMefoiCjsLucu)I0MGJ6G0HPCHW0qCPH)JMhH)N0jczcQeSXrujKIdOtiLp(fTrOPiBZpkveokdv(FZQiYHeFbq)1FOD6uk)hjl(ut8BKPuwPk8T(8sNKwMv(P60tD641wvAMfc3Ns5FbQqXByXlsRmCE4EhkJiE9uLH(yHQWDsE1OCYSmzbKSkx4TuvGwBIZdDoMnuKAM)tVeGnUMslH46fT)tHFWimjajytWrayjqzO)Bk6R6AFVfHyRsRzXxpqBKXdE0gzCWrBKqe(w38rexrRDM46xdtgV0MX)1S9j3WvXRmBe2y9XiCXQHrsfQrYSe4abPfpEa60J0uY9t6iiiaXlJB8Z1cW3KNpI4(sgTGISLQgaZa4mrytWrayjeN8cmio7dyGo9itcP8bs5dKYhBkFS8eerWDCC2tn8jarSpae24MIGWc48HN4Wd6)x)vAc)BSDd(fjH6I0jIX0)dJe(xkfq8NuZFh5WZTXjOGJ5c)0AGZ)tRfr8nGbhxeEPwWpuEYaG48BWbuD25F1Xtn8jS84kqlxh7MTCnpuLSCTiH4x(WY1kkogDcqcocqkFOHlR)9wNpuu2qf1kPz8w)3IRFeMeSj4iO0jqXXrZcToDCkIJzIBu4ygke)V3ye0vTCctCLJtye4boLho8WVOPBv9H2VBuE8k8JQWJw105kvnD(WQDVNl3305(RqOQPZ7uD3p)p13jQWtwv)GT8QAnDEOk8GvnDEPk8vRQFOV4pU)Sv4HRWXv1)UTEVTMoFsvtN3VA9YRR8zv4rQA682v1Z9))pa4zQWd4RMT8gi3PcDvnDgxHRvT79(6H7wHZu105vQQF0VmFfGTRWhOQPZOQn277U9Xvy)QMoVzv9V)()U)FqfoFvtNlv9IMUp1gFJ1wy1HlV0WLo3HwF5lny0OHNDq16NEXLRRhU05MT(iw2XM7e9gD(bRoh(64Td))uq8DlE3MU)xv9p9sdRhmA26dJx3x1W3fFpFh6C6C68rB8FEVrdwC51wXNPJXxEo8hgAIB7Fyt3)XNQP7)5mnDV7mnD)vZ009xpdE8Pd6JMoOJovqnDUslH9Hthw3)PwI39pDraTeT3PLS7FE6KEIPd6KTKY)LwkHhA6KEWwI2lnD0E1wkH)1PJ2Sth0HNoOXTKznTup(Kwc79BjT)SPlIpB6Gosl52B3sU9ZNoPNz6GoqlP8xmD0UZ0b5APEmDpcUwlfWVC6OT70bntlfWR0sU9VnDs3E6GEGwYTrTKB)7tN0pE6G63sU9MTKB)h(WM9tp95hUKFBKV9F6YJUyVlexxVNS7dMUeMVLs4stfMpGd109)5f)DwVx)LV0Gt075w)I9EUNE0WfgSr)HN9PhmAHblT699Y9VqVfo)fgUYQD3DHElTWGlCQb1lVYQv1)E79pFMfhnyLfx(cNvOzRC34t(Zw6SdgTWARwT(zxBup)(H)w1FLHNBPLhn4pz5N9pKcRZUNFWG6tUwVLwD4Q)Lpi7UxS3QlS4PxT3cN)0d)RgS4gxS3Z9TEU6HJgSYdYA6(B(Pcg7yZD2(xmSl46xC4sH68pLZ0LGhVuO7IEICpjyKV2(n7v)OC2g1(hFQbRmy1NCPLxAWlVsQqFub7U5)4pALVzV6Q1xJAnpkFHMU39qnD9dU)MDT7jV)0rdwz1Lx487PXqHC6LxB0cdw5PEYExy1vwC9EXJhwzXNSFVLo)IN6CRn8cNDX6VYklU8Z(nOrJqDVQP7V6qnD)KdTr)bxy5Nne2U69uKnD)1hQP7)9L(uFN4t27CLIU(3og0s7P6S7fx(sd2tu(Qu17pEQy2CFD9zrQ6N6l8Ja)VpiBM)p
```

### Рядок 2 — `Професії Товари 80` (951 предмет, 23 підгрупи + 4 операції)

```text
nQz3p2XrADynZXRKLvu0Ine2iU5OGxyb5e11hVVvvrrcT7YkecIiKeeChNzgFu8OXEMJMzSxhUYEmoR5gYQyygPiIYg)haAYq8gNXXos(w(Q6WYsZY3gecbSG0(xaQ6p(9BMjoiF18m9PR3N3U76TRQ6UN7wV6R8I)2FJFRx6x7LF1rZgNF36RKVF9VB(21xTE76DgNVv((59Y7wFL8DghR(2J(W1x(5T2OZp7Nn)259A3XTY3zC9vZFs(21Vr925DZ3TE78hM3T9)(O(gO5JvOOPY3soNTko7Nk)TZ3T(61BN)46TRFZj53jVBBeVF9oLDY79vZE2JUt7uVD(U57w)MJR3EC(2T(2V(Q57usZ2Mf8HzpF(TRVw7VDVYbqxt)o5BN)O8h0DunUEN83T8NThNF)8TZ3lVF(2LdN(yeZprpLgiPcKbKfKdKhKasbfabhcCOWHchkCOWHchkCOWHchkCO9ocvjZSNT9K93kF76RuVvE389Y3RCg69QVwEVY5)2tl73EQR)usOkzZNUNCG8GcGI9KXmqIgM9lLF389Z7xFL8U1)ETNWVx3fX6RwFT8hN3pFNj53kFN87xFT2l47vsG2e5tkxBZ3nVB(d6sMO1kZE2hNa(EdyBZC2(JHOZhYpxhfmZ(QpoH6DY7M3Vpl2V0TF7X57LVt9wm8bB22toqEqciDGsP8ZTyHex(yDG0vJetwz2pFEN2RtLleLln8kvEVb1J7(9U2iv5xONmGCG8GeqkOaOiO0aPiYkISAbbhkCOWHchkCOWHchb4iahb4iahb4iahb4iahb4iahr4ichr4ichr4ichr4ichr4ichj4ibhj4ibhj4ibhj4ibhj4i17ivvvbYaYcYbYdsa17ij2(73KuvZNOJcMEkvvnZL)Jl3QVCV06RuQiNK3P8VLQKsbY2Jl3rT(Q59Z3VCZ2Yo23yj)69KckakcknqMkqgqwqEqiYgezdISbr2GiBrKTy)CiYohi4Wbho4WX2cho4WdhEK9E4WdhE4WdhE4WdhE4WdhcCiWHahcCiWHahcCiWHahcCOWHchkCOWHchkCOWHchkCeqlcOfb0IaArGTazvezvezvezvezveoIWreoIiYre5eICcroHiN0zN5Zwc8E57019)Q5DZFC((1VrEV6ThgRmvkDFqpfbLAjFvP0DGmGSGCGIGqBnOTg0wdARbT14bjGuqHbYI2ArBTOTw0wlARLTf5Nf5Nd5Nd5NdoCWHdoCiEoephINhXZJ45ru8ikEKPEKPEezpIShrwqKfezbzQahcCiWHahcCiWHahAO9wPfkoqHkqwqoqki02aBBkF8okAg2wezvezveTnISkISkHJ8eoYt4ipHCjHJ8eCKGJeCKGd0h3G(4g0h3G(4g0hVSKGbsaPGs9omgZSQpBD4Fy(tQ3U(B95xlwAPTzUNUhDe9efIkXaXiXeqBfrdrAZsBwAZsBwAZsBwAZsBoAZrBoAZrBoAZrBoAZrBoAZrBEAZtBEAZtBEAZtBEAZtBEAZtBcTj0MqBcTj0MqBcTj0MqBcTP0MsBkTP0MsBkTP0MsBkTP0wG2c0wG2c0wG2c0wG2c0wG2c0wK2I0we2SMHBBynwqoqEqcif0qbFiyYNPNS9umPZ(P)Cwvz(o5pUSUY8D7RjJPqZCR0JPbmvvr0q0s0rujgjYGzyZmSzLY(buiYGzyeSmDSmDSmUwgx7qCnvjlXdSvHOsmqmsCihmgCkXyWPeJbNsmgCkXyQ8efIkXaXirAZqBQF2VWJ7QIFF8idAxPE7Z(P)sTPTU5M9yyaTr5rnTQ)O2hbZUp7J(w5gx5ayNoSC7UbuiMag4wlvqdiJqPcAazZkvqdOHOLiJBKnlXTMOTeTLGnFvfrOWB7MqQ347xysHCG8GeqkOaOiieV(fMuidi4WdhE4WdhE4WdhE4WdhcCiWHahcCiWHahcCiWHahcCOWHchkCOWHchkCOWHchkCOWraocWraocWraocWraocWraocWreoIWreoIWreoIWreoIWreoIWrcosWrcosWrcosWrcosWrcosdoKQkqgqwqXHIDXG77igCFhH3YuSkrUVwCJjXvr0q0s0rKX1jePchv4y64OnpT5PnpT5zeeU1u3JuSqrqPEsRQazAF6FfYcYbYpqMhZhm57wFL63m)DXJlT8ikVx9Bu)7N)t6VXzkOnZFQcADy0hRdJ(yDy0hRdJ(y9y0hRhJ(y9y0hRhJ(y9y0hRhJ(y9y0hRhJ(y9y0hRVI2m0MH2m0MHkmuHHkmuHWmtyZe2mHntoqZyMjmZuMzkZmLzMsBkTP0MsBkTP0MsBbAlqBbAlaBsv1WfwXRDtfZQ((PNzddfM2WWAVSbuFydO(Wgq9HnG6dBa1h2aQpSbuFydO(Wgq9Hn4DePnpT5PnpT5PnpTj0MqBcTXl1bEPMtX0gzNBoBtlNTPLZ20YzBA5SnTj25oXo3CoO2e7CZPJA50rTj25oXo3CsQwojvlNKQLts1YjPAtSFE5jm(eDep2tSBEIDZtSBEIDZtSBEIDZtSBEIDZtSBEIDZtSBEIDZtSBEIDZtSBEIDZtSBEIDZtSBEkqBXWm7JEDgV9W7RAC(DAFjF3pF36R1(oAEZ(2gBM)69ycyQIOB4SzYdsaPGcGIG6EbBEx557nqgqEqYazgiB)RPZ7C4QSZHr6ComsNZHYxNdLVohkuDouO6COq158mcO6058myc3xHILdSd0MWKeDQCoHIvgmLbtzWugmLbtzWuEaPmUbg3aJBGhBbESfOTaveOIaveOIivePIiZ3idwKriYiKyesmcjMKjMKjMKjQirfjMVjAd3gZXXODCOsNh3nXXrnDCuthh10XrnDEm9mN3qfwQale25T0ML2S0ML2S0ML2S0ML2C0gRa8ScOmt)t3tEqciDGcdfvLzCpqyBjSTKbu)ntDIziECMLooZshNzPJZS0Xzw64mlDCMLooDshNoPtybPWcsXtfEQWtfEQWtfSowyDmNMQteAJv3QmCQufbKckmqAfidihiefCzqv0wwYQSKvzjRYs2a78epiQelNiwSf7(Qs8UOmKCrX1pVixu8a59xI8(lX27V0gPKTpsdVFxV3A6JP3wI517rprHycOwr0q0sKbtzWugmvjgigjsBbAlqBbAlqBbAlqBbAlqBbAlqBrAlsBrAlsfrQisfrQisfrQirfjQirfjEaLGnNPV7N3nu)6DgiWz7FOMLbC5gdyJrqPbYvbYaQ)jN6BVl7n7qV2T8oF5HI011X3)HxuibKckakoqkAHIwOOfkAHch9FYefTOTPH9tJdfu(25V3LRrZqS5J40ZNRPNpxtFc3I2NCdRH0xEP3hVJ8djx5fx3ts)Yp8P(VjQcjioA)sDLQHZfsv)hxIxumvCrXuXfftfxumvCrT9xse1YD1YDf34qcyKejGrsKaU3UWvfjCvrcxvKWvfjCvrcxvKWvfjCvrcxvKWvfjCvrcxvKWvfjCvrcxEJeeUVc3x5a7lZmLPJY0rz6OmhugmLbtpqW4HzGXnW4gyCdUUkbjey6gOHaneOHanePHinePHipJePIiJqIriXMLyZs8ypXiKyMHjyjrmbljYUHr2nmIvekrSIqj6tD3bsIddTkLp5K26bT860FHoQ)B7XRCASA5de749uaueuF5xmG63ufk1tTpg)233tsDDFWBs5fK397s5nlpGgl2A00LsITQe1B2JMM5U5Il)8HYheZX6aDac9G3maD7t0w5gaFpymdGpFSB8LMFYdp6x25jMKp(Kzp1N3x82lmjFSjZo5J6d78jMm7h)rUKWM5V(KM5wzs(0tM9mpopkTZmPzUBojBN0m)PMKFUjZ(IFMxsrZCp9K8RpPzUDMKFWKB8LMxV1x9IlT5YRT6YR(Ap5StFKpB2Xp8k)bJlQRVr9w1xR8UQZ3FR1U001xF5ZoDYIVYQlpB66p5SNo)ETF(uFu73s7vglvF5XV4cRVY0nBg9xnzVFZfwF65w7IBuCSx(TkFZQLdY9l)yZO)uTzu9to7R8iD)DY3p)HTNO)GYAHlhODT67DIMrF)tKprPXNa)7Xp0)2m6p7W)8lC4)9yhzV)ZBZKMrnhsXtCK96V4W))8x)W))CRCyjN(in)V8W)8zosRV5H)z7rKDQd)Zp3rcE(ir7Pp8U)6h5N35W)8do0)w(NFMMrF6no1wlS4AxA6lUWL36clC5xA9LxA6TwC5Z(stxFPPRU5O3AXZVWsRC(L3yZ5FWslS6stp)lpD2ABS5Kz)eh8FF1ZT(0no3AN)SpJ51Ey3p8BS6zNU(sxCZjBD2lU(cLEHFHz)yl)ARU26t)vx7B(l2VT5EWktNo7x)IlS6MlV5RFYQhEHf2CPZ9kBUWsR8kl)7m9C36clC5VXLNT86t34KvnJ(bFQT097SlEH2oGBDHLxTnLN9mxyHl)vsc)PZm2yR(YJV00vp7ARVX0ZF(FU9wDT1VWcNVD))uJ7aHz9YHWxFHzN0DRzLF9LNUX0n)ARU2QtFRngYKtAEi4F5n(6lmBYwxS)i8zml1mQ5gNQz0FBZOFqZO)UrnJ(7NVz0)WKMr)JwPAJMr)ttAg9p)fAg9VmxZOhwoq(xpxZO)T(JOQdKknJ(37pwQ()7yPz0)XNASYbB3)5jLMr)xnJ(VBg9dl4)ZKMr)VTP237PAg9x)u3AXPNFTVz7r)dKdz87)unJ(BU0pQCH4RTWRXRfZ(IDBA1v42EWfw7stpWU8tU(0n2CTLw5x5ZSN)O(F5GXRFt4YB5eWp8KvN4)d
```

### Рядок 3 (опційно) — `Резервні операції`

```text
TjvZonruy0qRis1IqRieJcLAO4VjtRaXTasJMirSdM4oMBN5MEVzAVZn3zgO6kCwyyNgwGBCHPpbgmertut6tWz6Japc(eyMHcmlC398DoF5C(((Ud0zd912C1xV(lQTrA5m4l4q8DCy4o4a8RW9lGFJ)ed)A47d3p8tzwmLHC0YL1MTa(8CHFa)ehHFyiNC(OkFeFlChCy47Wrr9htTyQsDwY30J7i4Igt1t3MlIET5t5nyY8Nb19Lu1kmkrg4SfvP4wuJaDMJuYfngroDKbRru2uV)Rp4sgiDjmygm8iYjId4PQppNrIUWjIYucdwcxC38bK6oBrxJ0oOfP96kUjTtDU16uLjv4LEV6njM2n5UEP6AseM0M1Oshxpd54jHBWuuxMttRklO5E8jmVsyrvM(Egbw(ks08pKCmEdHJI(CNTFs)Ad01MsLV0Ni84EVjN2XTiEMmDpIPTo)TuwNwK2R2wYvu3CAiBVklOnBbR6TINTGwCrCK7vUsIYhiCuTin7ZKSbvuyxHiZTqhzeBnQl1BzHJGUN7PwwSI2XNbEM7kePrGF)zPyztm0U5XvqwmsAC1uyudmgYH8g4AdHXhaxpNgMGHjJd7J0s4nUr3hNeEtClmvXYAyAuaZuSIgkAGBh5WWLWLRIS9IVINQ)VkQRNJPDIvv)k6o(ktQB1Ljn9CzbKt(S5YwUoryZQ1WN30IjhZL5S9s9V1XRgdKPkY2D(KHAUCA4ovXDz4EmCFgEadp0iZ)a
```

### Як сканувати аукціон у TSM 4

- **Повний скан:** відкрийте аукціон → вкладка **`Сканировать`** (`Scan`) → запустіть повний скан (`GetAll`). Після завершення зробіть **`/reload`**, щоб зберегти базу й заповнити кеш клієнта `itemcache.wdb`.
- **Скан вибраних груп (надійніше у вечірній пік Warmane):** вкладка **`Обзор`** (`Browse`) → виберіть потрібні групи ліворуч (наприклад, `Самоцвіти`, `Злитки`, `Трави`) → **`Сканировать группы`**. Після закриття аукціону `ProfessionForge` перерахує план автоматично.
- **Червоні `?` у `Grouped Items` (зокрема в `enUS` або після очищення `Cache`):** у WoW 3.3.5a файл `Cache\WDB\<локаль>\itemcache.wdb` окремий для `ruRU` й `enUS`. Один повний скан аукціону в поточній мові клієнта + `/reload` заповнить кеш, і всі `?` перетворяться на назви *(у самому `ProfessionForge` назви є завжди, без кешу)*.

---

## 4. Варіант B — Налаштування для TradeSkillMaster 2.8.3

### Крок 1. Імпорт груп

Готові рядки (разом і по категоріях) лежать у **[TSM_GROUPS.md](TSM_GROUPS.md)**:
1. `/tsm` → **Groups** → створіть кореневу групу **`Професії Реагенти`** → **Import/Export** → увімкніть **Move Already Grouped Items** → вставте рядок із Розділу 1 [TSM_GROUPS.md](TSM_GROUPS.md).
2. Створіть другу кореневу групу **`Професії Товари 80`** → вставте рядок із Розділу 2 [TSM_GROUPS.md](TSM_GROUPS.md).

### Крок 2. Створення операцій у `/tsm → Operations`

| Модуль TSM 2.8.3 | Назва | Поля | Куди прив'язати (`Groups → Operations`) |
| :--- | :--- | :--- | :--- |
| **Shopping** | `80% Market Помірний` | Maximum Auction Price: `80% dbmarket`; Show Above Max: `✓` | `Професії Реагенти` |
| **Shopping** _(резерв)_ | `110% Market М'який` | Maximum Auction Price: `110% dbmarket`; Show Above Max: `✓` | За потреби на термінову докупку |
| **Warehousing** | `В банк` | Усі кількості `0` | `Професії Реагенти`, `Професії Товари 80` |
| **Auctioning** | `Товари 80 — Поштучно` | Post Cap `3`, Stack `1`, Duration `24h`, Undercut `1c`, Min `max(95% dbmarket, 120% vendorsell)`, Normal `130% dbmarket`, Max `250% dbmarket`, Below Min `Don't Post`, Above Max `Post at Max Price`, Cancel Undercut `✓`, Repost `1g` | `Професії Товари 80` |
| **Auctioning** | `Товари 80 — Розхідники` | Post Cap `5`, Stack `5` (Cap `✓`), Duration `24h`, Undercut `1c`, Min `max(90% dbmarket, 120% vendorsell)`, Normal `125% dbmarket`, Max `200% dbmarket`, Repost `50s` | `Алхімія`, `Кулінарія` *(Override Parent Operations)* |
| **Auctioning** | `Skinning_Normal` | Post Cap `10`, Stack `20` (Cap `✓`), Duration `48h`, Undercut `1c`, Min `105% dbmarket`, Normal `130% dbmarket`, Max `200% dbmarket`, Repost `50s` | `Професії Реагенти → Шкіра і луска` *(Override)* |

### Крок 3. Сканування в TSM 2.8.3

- **Повний скан:** аукціон → **AuctionDB → Run GetAll Scan** → одразу зробіть **`/reload`**.
- **Скан груп (без дисконектів у пік):** **AuctionDB → Scan Selected Groups** (таблиця відповідності груп професіям є в [TSM_GROUPS.md](TSM_GROUPS.md)).

---

## 5. Кілька акаунтів

Сканувати аукціон достатньо на **одному** акаунті. `ProfessionForge` сам передає нові ціни всім довіреним персонажам онлайн (`Настройки → Синхронизация`), і для кожного предмета лишається новіша:

- **TSM 4:** ціни всіх просканованих предметів записуються в базу TSM на іншому акаунті. Його підказки, `dbmarket`, `dbminbuyout` та операції бачать новий скан без `/reload`. Ринкова ціна може трохи відрізнятися між акаунтами, бо TSM рахує її з власної історії кожного.
- **TSM 2.8.3, Auctionator або без аддона аукціону:** ціни реагентів бачить лише `ProfessionForge`.

Групи й операції TSM між акаунтами не передаються, їх треба імпортувати на кожному.
