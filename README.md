# MovieLens + Neo4j

## Схема графа

```text
(User {id, gender, age, occupation})
       |
       | [:RATED {rating, timestamp}]
       v
(Movie {id, title}) ----[:IN_GENRE]----> (Genre {name})
```

```mermaid
flowchart LR
    User["User"]
    Movie["Movie"]
    Genre["Genre"]

    User -->|"RATED (rating, timestamp)"| Movie
    Movie -->|IN_GENRE| Genre
```

**Властивості вузлів:**
- `User` — id, gender, age, occupation
- `Movie` — id, title
- `Genre` — name

---

## Частина 1 — Відповіді на питання про модель

### 1. Які сутності стали вузлами, а які — ребрами? Чому?

- **Вузли:** `User`, `Movie`, `Genre`
- **Ребра:**
  - `(User)-[:RATED {rating, timestamp}]->(Movie)` — оцінка користувача
  - `(Movie)-[:IN_GENRE]->(Genre)` — фільм належить жанру

Усі інші атрибути — **властивості вузлів** (`title`, `gender`, `age`, `occupation`).

**Чому так:** користувачі, фільми й жанри — самостійні сутності зі зв'язками між ними. Оцінка — це зв'язок User–Movie, а не окремий об'єкт у MovieLens.

### 2. Рейтинг — ребро чи окремий вузол?

**Обране рішення:** рейтинг на **ребрі** `RATED`.

| Підхід | Плюси | Мінуси |
|--------|-------|--------|
| **Ребро з властивостями** | Простіший шлях User → Movie; менше вузлів (~1M) | Складніше шукати «усі п'ятірки» як окремі об'єкти |
| **Окремий вузол Rating** | Зручно фільтрувати рейтинги як сутності | +1 вузол і +2 ребра на кожну оцінку |

Для типових задач MovieLens (рекомендації, шляхи, спільні перегляди) ребро з властивостями — оптимальніше.

### 3. Чому жанри — окремі вузли?

1. **Many-to-many** — один фільм має кілька жанрів, один жанр — багато фільмів.
2. **Спільний об'єкт** — `"Comedy"` як один вузол, а не тисячі однакових рядків.
3. **Ваги на ребрі** — `(Movie)-[:IN_GENRE {weight}]->(Genre)` для рекомендацій.

---

## Частина 2 — Завантаження даних

Файл: `queries/part2_load.cypher`

Перед завантаженням: `python convert.py` (перетворює `.dat` → CSV у `import/`), потім `docker compose up -d`.

### Крок 1. Constraints (індекси)

```cypher
CREATE CONSTRAINT user_id_unique ... ON (u.id);
CREATE CONSTRAINT movie_id_unique ... ON (m.id);
CREATE CONSTRAINT genre_name_unique ... ON (g.name);
```

Роблю це **першим**, ще на порожній базі. Unique constraint одночасно гарантує унікальність і прискорює `MERGE` — Neo4j швидко знаходить вузол за `id` / `name` під час імпорту.

### Крок 2. Користувачі

`LOAD CSV` + `MERGE (u:User {id: row.userId})`. Використовую `MERGE`, а не `CREATE`, щоб при повторному запуску скрипту не з'явились дублікати. `toInteger()` для age і occupation, бо з CSV все приходить рядками.

### Крок 3. Фільми і жанри

Один прохід по `movies.csv`: спочатку `MERGE` фільму, потім `UNWIND SPLIT(row.genres, '|')` — розбиваю рядок `"Comedy|Drama"` на окремі жанри і для кожного роблю `MERGE (g:Genre)` + `MERGE (m)-[:IN_GENRE]->(g)`. Так не читаю movies.csv двічі.

### Крок 4. Рейтинги (~1 000 000 ребер)

```cypher
CALL apoc.periodic.iterate(..., {batchSize: 10000, parallel: false})
```

Одна велика транзакція на мільйон рядків у мене падала б по пам'яті. `periodic.iterate` ділить роботу на батчі по 10 000. `parallel: false`, бо в тілі `MERGE` на вузлах — паралельні потоки можуть конфліктувати. На ребрі `MERGE (u)-[r:RATED]->(m)` + `SET r.rating, r.timestamp`.

### Крок 5. Перевірка

Після імпорту рахую вузли і ребра — якщо щось не сійшлось, одразу видно:

```text
users    6040
movies   3883
genres   18
ratings  1000209
in_genre ~5500
```

---

## Частина 3 — Пояснення запитів

Файл: `queries/part3.cypher`

| # | Що робить | Чому саме так |
|---|-----------|---------------|
| 1 | Thriller-фільми з avg rating > 4 | `MATCH` через `Genre → Movie ← RATED`, потім `avg()` |
| 2 | Користувачі з >50 п'ятірок | Фільтр на ребрі, агрегація `count(m)` |
| 3 | Фільми, які обидва користувачі оцінили ≥4 | Симетричний патерн `(u1)→(m)←(u2)` |
| 4 | Жанри з високим середнім рейтингом | Агрегація по жанру через фільми |
| 5 | Рекомендації за схожими смаками | Спільні високі оцінки → фільми u2 → `NOT (u)-[:RATED]->(m2)` |
| 6 | Найкоротший шлях між користувачами | `shortestPath` через `RATED` |

### Запит 6 — інтерпретація довжини шляху

| Довжина | Значення |
|---------|----------|
| 2 | Один спільний фільм |
| 4 | Зв'язок через 1 проміжного користувача і 2 фільми |
| 6 | Через 2 проміжних користувачів і 3 фільми |

**Приклад з моєї БД (User 1 → User 2):** `["User 1", "Awakenings (1990)", "User 2"]` → довжина 2.

**Як читати довжину 4:** User A і User C обидва оцінили один фільм, User C і User B — інший. Прямого спільного фільму між A і B немає.

### Результати запитів (частина 3)

**Запит 1 — Thriller, avg > 4.0** (перші 10 рядків):

```text
m.title                              | avg_rating
-------------------------------------|-----------
Silence of the Lambs, The (1991)     | 4.35
Matrix, The (1999)                   | 4.32
Manchurian Candidate, The (1962)     | 4.33
Taxi Driver (1976)                   | 4.18
Reservoir Dogs (1992)                | 4.14
Seven (Se7en) (1995)                 | 4.11
Aliens (1986)                        | 4.13
Terminator 2: Judgment Day (1991)    | 4.06
Diva (1981)                          | 4.05
Nikita (La Femme Nikita) (1990)      | 4.01
```

**Запит 2 — користувачі з >50 п'ятірок:**

```text
u.id  | count_movies
------|-------------
4277  | 571
4169  | 476
3032  | 466
4448  | 434
5100  | 424
1680  | 406
549   | 402
2909  | 396
3391  | 387
1285  | 377
```

**Запит 3 — User 1 і User 2, обидва ≥4:**

```text
m.title
------------------------------------------
Awakenings (1990)
Saving Private Ryan (1998)
Driving Miss Daisy (1989)
Dead Poets Society (1989)
To Kill a Mockingbird (1962)
One Flew Over the Cuckoo's Nest (1975)
```

**Запит 4 — жанри з avg > 3.5:**

```text
g.name       | avg_rating | count_ratings
-------------|------------|---------------
Film-Noir    | 4.08       | 18261
Documentary  | 3.93       | 7910
War          | 3.89       | 68527
Drama        | 3.77       | 354529
Crime        | 3.71       | 79541
Animation    | 3.68       | 43293
Mystery      | 3.67       | 40178
Musical      | 3.67       | 41533
Western      | 3.64       | 20683
Romance      | 3.61       | 147523
```

**Запит 5 — рекомендації для User 1** (similar_users ≥ 5):

```text
recommended_movie_title                        | similar_users | avg_rating
-----------------------------------------------|---------------|----------
American Beauty (1999)                         | 2770          | 4.69
Star Wars: Episode V - The Empire Strikes Back | 2487          | 4.59
Raiders of the Lost Ark (1981)                 | 2231          | 4.66
Silence of the Lambs, The (1991)               | 2224          | 4.60
Matrix, The (1999)                             | 2142          | 4.66
Shawshank Redemption, The (1994)               | 2035          | 4.71
Godfather, The (1972)                          | 1938          | 4.74
Braveheart (1995)                              | 1934          | 4.61
Terminator 2: Judgment Day (1991)              | 1998          | 4.46
Star Wars: Episode VI - Return of the Jedi     | 2083          | 4.49
```

**Запит 6 — shortestPath User 1 → User 2:**

```text
path_length | path
------------|--------------------------------------------------
2           | ["User 1", "Awakenings (1990)", "User 2"]
```

---

## Частина 4 — Супервузли

Файл: `queries/part4_supernodes.cypher`

### Пояснення запитів

| Крок | Що робить | Чому так |
|------|-----------|----------|
| 1 | Топ-20 вузлів за degree | `size([(n)--() \| 1])` — загальна кількість ребер |
| 2 | Вузли з degree > 1000 | Поріг для «аномально великих» вузлів |
| 3 | Статистика по label | Порівняння avg/max degree між типами |
| 4 | Degree жанрових вузлів | Жанри теж хаби через `IN_GENRE` |
| 5 | PROFILE: супервузол vs звичайний | Демонстрація різниці в плані виконання |
| 6 | PROFILE через Genre Drama | Запит, що «зачіпає» жанровий супервузол |

### Відповіді на питання

**1. Які вузли виявилися супервузлами?**

| Тип | Приклад | Зв'язків (degree) |
|-----|---------|-------------------|
| Movie | American Beauty (1999) | **3430** |
| Movie | Star Wars: Episode IV | **2995** |
| User | User 4169 | **2314** |
| Genre | Drama | **1603** |
| Genre | Comedy | **1200** |

**2. Чому запит через супервузол повільніший?**

Індекс знаходить вузол швидко, але не зменшує кількість **ребер**, які треба обійти. Супервузол з 3430 ребрами `RATED` змушує Neo4j:
- прочитати тисячі ребер з adjacency list;
- розширити великий проміжний результат (наприклад, 3430 користувачів);
- передати його наступному оператору.

Звичайний фільм з 75 оцінками робить те саме, але в багато разів менше роботи. Індекси прискорюють пошук вузла, але не **обхід його ребер**.

**3. Яку стратегію застосувати?**

З лекцій — **supernode mitigation** (обхід «важких» хабів):

1. **Genre — теж супервузол.** Drama має 1603 ребра `IN_GENRE`. Для частих фільтрів по жанру можна тримати рядок `genres` на `Movie` (денормалізація), а вузол Genre лишати для аналітики.
2. **Не проходитись через Genre без потреби** — у запиті 1 іде `(Genre)<-[:IN_GENRE]-(Movie)`, це нормально для навчального завдання, але на великих даних краще фільтрувати по property або мати індекс на зв'язок.
3. **Популярні фільми (American Beauty, 3430 RATED)** — не тягнути всіх користувачів без `LIMIT`; для топ-N можна заздалегідь порахувати популярність при import.

### Результати запитів (частина 4)

**Крок 1 — топ-10 вузлів за degree:**

```text
label | name                                    | degree
------|-----------------------------------------|-------
Movie | American Beauty (1999)                  | 3430
Movie | Star Wars: Episode IV - A New Hope      | 2995
Movie | Star Wars: Episode V - ... Empire       | 2995
Movie | Star Wars: Episode VI - Return of Jedi  | 2888
Movie | Jurassic Park (1993)                    | 2675
Movie | Saving Private Ryan (1998)              | 2656
Movie | Terminator 2: Judgment Day (1991)       | 2652
Movie | Matrix, The (1999)                      | 2593
Movie | Back to the Future (1985)               | 2585
Movie | Silence of the Lambs, The (1991)        | 2580
```

**Крок 3 — статистика по label:**

```text
label | nodes | avg_degree | max_degree
------|-------|------------|-----------
Genre | 18    | 356.0      | 1603
Movie | 3883  | 259.2      | 3430
User  | 6040  | 165.6      | 2314
```

**Крок 4 — жанрові «хаби»:**

```text
genre     | movie_count
----------|------------
Drama     | 1603
Comedy    | 1200
Action    | 503
Thriller  | 492
Romance   | 471
Horror    | 343
Adventure | 283
Sci-Fi    | 276
```

**Крок 5–6 — порівняння обсягу обходу:**

```text
запит                           | результат
--------------------------------|---------------------------
American Beauty (супервузол)    | 3428 користувачів
Tom and Huck (1995) (звичайний) | 68 користувачів
Genre Drama, rating ≥ 4         | 1603 фільмів, 354529 оцінок
```

---

## Частина 5 — GDS алгоритми

Файл: `queries/part5_gds.cypher`

### 5.1 PageRank на графі фільмів

**Крок 1** — `CO_RATED`: два фільми з'єднані, якщо ≥1 користувач поставив обом ≥4. `weight` = кількість таких користувачів. `id(m1) < id(m2)` — уникнення дублікатів. `LIMIT 5000` — топ-пари за weight.

**Крок 2** — проєкція `movieGraph` з вагою на ребрах.

**Крок 3** — PageRank: фільми, на які «вказують» інші фільми з сильними co-rating зв'язками, отримують вищий score.

**Топ-10 PageRank** (LIMIT 5000 пар CO_RATED):

```text
movie                                    | pageRank
-----------------------------------------|---------
American Beauty (1999)                   | 6.8303
Star Wars: Episode IV - A New Hope       | 6.7144
Star Wars: Episode V - The Empire...     | 6.4884
Raiders of the Lost Ark (1981)           | 5.4093
Silence of the Lambs, The (1991)         | 4.7264
Matrix, The (1999)                       | 4.7045
Fargo (1996)                             | 4.6589
Saving Private Ryan (1998)               | 4.1686
Godfather, The (1972)                    | 4.1065
Shawshank Redemption, The (1994)         | 3.9848
```

Проєкція `movieGraph`: 3883 вузлів, 10000 ребер.

**Що означає високий PageRank?**

Це не те саме, що «багато оцінок». Degree — популярність. PageRank показує, наскільки фільм центральний серед інших, які часто дивляться **ті самі** люди. American Beauty і Star Wars високі і за оцінками, і за co-rating — вони з'єднують різні групи смаків.

### 5.2 Louvain — спільноти користувачів

**Крок 1** — `SIMILAR`: користувачі з'єднані, якщо обидва поставили ≥4 одним і тим самим фільмам.

> Повний `LIMIT 50000` у мене падав з OOM у Docker. Louvain нижче — на підграфі топ-150 активних користувачів (≥3 спільних фільмів). PageRank відпрацював на CO_RATED (LIMIT 5000).

**Louvain — 2 найбільші спільноти:**

```text
communityId | cluster_size
------------|-------------
2115        | 76
4168        | 74
```

**Modularity:** `0.029` — низька, бо багато користувачів без `SIMILAR`-ребер.

**Топ-3 жанри:**

```text
communityId | top_genres
------------|--------------------------------------------------
2115        | Comedy (11676), Drama (11006), Action (8004)
4168        | Drama (16283), Comedy (11317), Thriller (5847)
```

**1. Чи схоже на «любителів бойовиків» / «арт-хаус»?**

Прямих міток немає. Обидві спільноти дивляться переважно Drama і Comedy; різниця — у 2115 сильніший Action (3-й), у 4168 — Thriller.

**2. Як перевірив?**

Запит топ-3 жанрів на communityId (крок 4). Якби смаки збігались, списки були б однакові.

### 5.3 Dijkstra — найкоротший шлях

На `userGraph` (ребра `SIMILAR`, hop = 1):

```text
user_from | user_to | hops
----------|---------|-----
4169      | 1680    | 1
4277      | 4169    | 1
```

Додатково на основному графі `RATED`:

```text
user_from | user_to | path_length
----------|---------|------------
1         | 100     | 2
1         | 500     | 2
100       | 600     | 4
```

Приклад: User 1 → User 2 через `["User 1", "Awakenings (1990)", "User 2"]`.

**1. «Тісний світ»?** Так — часто достатньо одного blockbusters (шлях 2).

**2. «Шість рукостискань»?** Тут навіть тісніше — типово 2 hops, не 6.

### Візуалізація графа (частина 5)

Підграф `CO_RATED` у Neo4j Browser (Star Wars та сусідні фільми):

![CO_RATED graph](graph.png)

*(якщо в IDE preview не видно дивитись `graph.png` у корені)*

Запит для знімка:

```cypher
MATCH (m1:Movie)-[co:CO_RATED]-(m2:Movie)
WHERE m1.title CONTAINS 'Star Wars'
RETURN m1, co, m2
LIMIT 25;
```

---

## Частина 6 — Аналіз і висновки

### 1. Граф vs SQL

Найбільша різниця для мене — **запит 6** (найкоротший шлях). У Cypher це буквально:

```cypher
MATCH p = shortestPath((u1:User {id:'1'})-[:RATED*..10]-(u2:User {id:'2'}))
RETURN p;
```

У SQL довелось би будувати рекурсію через таблицю `ratings`: на кожному рівні join «користувач → фільм → інший користувач». Для 6040 users це або дуже повільно, або складно обмежити глибину. Приклад ідеї (PostgreSQL):

```sql
WITH RECURSIVE path AS (
  SELECT 1 AS user_id, ARRAY[1] AS trail, 0 AS depth
  UNION ALL
  SELECT r2.user_id, path.trail || r2.user_id, path.depth + 1
  FROM path
  JOIN ratings r1 ON r1.user_id = path.user_id
  JOIN ratings r2 ON r2.movie_id = r1.movie_id AND r2.user_id <> path.user_id
  WHERE path.depth < 5 AND NOT r2.user_id = ANY(path.trail)
)
SELECT * FROM path WHERE user_id = 2 ORDER BY depth LIMIT 1;
```

Запит 5 (рекомендації) теж зручніший у графі: «знайди сусідів через спільні оцінки, потім їхні фільми» — це природний traversal. В SQL — кілька self-join по `ratings` і вкладені subquery.

### 2. Де граф програє?

Якщо мені потрібен простий звіт «середній рейтинг по всіх фільмах» — SQL виграє без обговорень: `SELECT movie_id, AVG(rating) FROM ratings GROUP BY movie_id`. Граф тут нічого не спрощує. Так само експорт у CSV, pivot-таблиці для ментора, batch ETL — реляційна модель зручніша. MovieLens історично взагалі йшов як `.dat` таблиці. Граф я б обрав там, де важливі **зв'язки**: рекомендації, шляхи, спільноти (частини 3, 5).

### 3. Покращення схеми

**Запит 1 (Thriller + avg > 4):** зараз проходжу через Genre-супервузол. Можна зберігати `genres` рядком на Movie (воно вже є в CSV) і фільтрувати `WHERE m.genres CONTAINS 'Thriller'`, або порахувати `avgRating` на Movie один раз при import.

**Запит 5 (рекомендації):** фільтр `rating >= 4` на кожному ребрі RATED — дорогий. Допоміг би індекс на властивість ребра або попередньо матеріалізовані `SIMILAR` (як у частині 5), щоб не рахувати спільні смаки з нуля.
