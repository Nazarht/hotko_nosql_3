// ============================================================
// Частина 4 — Виявлення супервузлів
// ============================================================

// Крок 1. Топ-20 вузлів за загальною ступенем (degree)
// degree = кількість інцидентних ребер (вхідних + вихідних)
MATCH (n)
WITH labels(n)[0] AS label, n, size([(n)--() | 1]) AS degree
ORDER BY degree DESC
LIMIT 20
RETURN label,
       CASE
         WHEN n:User THEN 'User ' + n.id
         WHEN n:Movie THEN n.title
         WHEN n:Genre THEN n.name
       END AS name,
       degree;

// Крок 2. Супервузли за порогом (degree > 1000)
MATCH (n)
WITH labels(n)[0] AS label, n, size([(n)--() | 1]) AS degree
WHERE degree > 1000
RETURN label,
       CASE
         WHEN n:User THEN 'User ' + n.id
         WHEN n:Movie THEN n.title
         WHEN n:Genre THEN n.name
       END AS name,
       degree
ORDER BY degree DESC;

// Крок 3. Статистика ступеня по типах вузлів
MATCH (n)
WITH labels(n)[0] AS label, size([(n)--() | 1]) AS degree
RETURN label,
       count(*) AS nodes,
       round(avg(degree), 1) AS avg_degree,
       max(degree) AS max_degree,
       min(degree) AS min_degree
ORDER BY label;

// Крок 4. Жанрові вузли — теж супервузли (IN_GENRE)
MATCH (g:Genre)
RETURN g.name AS genre,
       size([(g)<-[:IN_GENRE]-() | 1]) AS movie_count
ORDER BY movie_count DESC;

// Крок 5. Порівняння продуктивності: супервузол vs «звичайний» фільм
// 5a. Супервузол — American Beauty (3430 ребер RATED)
PROFILE
MATCH (m:Movie {title: 'American Beauty (1999)'})<-[r:RATED]-(u:User)
RETURN count(u) AS users;

// 5b. Звичайний фільм (~50–100 оцінок)
PROFILE
MATCH (m:Movie {title: 'Tom and Huck (1995)'})<-[r:RATED]-(u:User)
RETURN count(u) AS users;

// Крок 6. Запит через жанровий супервузол Drama
PROFILE
MATCH (g:Genre {name: 'Drama'})<-[:IN_GENRE]-(m:Movie)<-[r:RATED]-(u:User)
WHERE r.rating >= 4
RETURN g.name, count(DISTINCT m) AS movies, count(r) AS ratings;
