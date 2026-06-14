// Запит 1. Знайти всі фільми жанру «Thriller» із середнім рейтингом вище 4.0:
MATCH (g: Genre {name: "Thriller"})<-[:IN_GENRE]-(m: Movie)<-[r:RATED]-(u: User)
WITH m, avg(r.rating) AS avg_rating
WHERE avg_rating > 4.0
RETURN m.title, avg_rating;

// Запит 2. Знайти користувачів, які поставили оцінку 5 більш ніж 50 фільмам:
MATCH (u: User)-[r:RATED]->(m: Movie)
WHERE r.rating = 5
WITH u, count(m) AS count_movies
WHERE count_movies > 50
RETURN u.id, count_movies;

// Запит 3. Знайти фільми, які User 1 і User 2 обидва оцінили високо (рейтинг ≥ 4):
MATCH (u1:User {id: '1'})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User {id: '2'})
WHERE r1.rating >= 4 AND r2.rating >= 4
RETURN DISTINCT m.title;

// Запит 4. Знайти жанри, чиї фільми стабільно отримують високі оцінки — середній рейтинг і кількість оцінок:
MATCH (g: Genre)<-[:IN_GENRE]-(m: Movie)<-[r:RATED]-(u: User)
WITH g, avg(r.rating) AS avg_rating, count(r) AS count_ratings
WHERE avg_rating > 3.5
RETURN g.name, avg_rating, count_ratings
ORDER BY avg_rating DESC

// Запит 5. Рекомендація «користувачі зі схожими смаками також дивилися»: для заданого користувача знайти фільми, які він ще не дивився, але високо оцінили користувачі з подібними смаками:
MATCH (u:User {id: '1'})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating >= 4 AND r2.rating >= 4
WITH DISTINCT u, u2
MATCH (u2)-[r3:RATED]->(m2:Movie)
WHERE r3.rating >= 4
  AND NOT (u)-[:RATED]->(m2)
WITH m2,
     count(DISTINCT u2) AS similar_users_count,
     avg(r3.rating) AS average_rating
WHERE similar_users_count >= 5
RETURN m2.title AS recommended_movie_title,
       similar_users_count,
       average_rating
ORDER BY similar_users_count DESC, average_rating DESC
LIMIT 20;

// Запит 6. Знайти найкоротший ланцюжок зв'язку між двома користувачами через спільні фільми:
MATCH (u1:User {id: '1'}), (u2:User {id: '2'})
MATCH p = shortestPath((u1)-[:RATED*..10]-(u2))
RETURN length(p) AS path_length,
       [n IN nodes(p) |
         CASE
           WHEN n:User THEN 'User ' + n.id
           WHEN n:Movie THEN n.title
         END] AS path;
