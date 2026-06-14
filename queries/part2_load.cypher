// 1. Схема (унікальні значення теж індексуються)
CREATE CONSTRAINT user_id_unique IF NOT EXISTS FOR (u:User) REQUIRE u.id IS UNIQUE;
CREATE CONSTRAINT movie_id_unique IF NOT EXISTS FOR (m:Movie) REQUIRE m.id IS UNIQUE;
CREATE CONSTRAINT genre_name_unique IF NOT EXISTS FOR (g:Genre) REQUIRE g.name IS UNIQUE;

// 2. Користувачі
LOAD CSV WITH HEADERS FROM 'file:///users.csv' AS row
MERGE (u:User {id: row.userId})
SET u.gender = row.gender,
    u.age = toInteger(row.age),
    u.occupation = toInteger(row.occupation);

// 3. Фільми і жанри
LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MERGE (m:Movie {id: row.movieId})
SET m.title = row.title
WITH m, row
UNWIND SPLIT(row.genres, '|') AS genreName
MERGE (g:Genre {name: genreName})
MERGE (m)-[:IN_GENRE]->(g);

// 4. Рейтинги
CALL apoc.periodic.iterate(
    "LOAD CSV WITH HEADERS FROM 'file:///ratings.csv' AS row RETURN row",
    "MATCH (u:User {id: row.userId}), (m:Movie {id: row.movieId})
     MERGE (u)-[r:RATED]->(m)
     SET r.rating = toInteger(row.rating),
         r.timestamp = toInteger(row.timestamp)",
    {batchSize: 10000, parallel: false}
)
YIELD batches, total, timeTaken
RETURN batches, total, timeTaken;

// 5. Перевірка
MATCH (u:User) RETURN count(u) AS users;
MATCH (m:Movie) RETURN count(m) AS movies;
MATCH (g:Genre) RETURN count(g) AS genres;
MATCH ()-[r:RATED]->() RETURN count(r) AS ratings;
MATCH ()-[r:IN_GENRE]->() RETURN count(r) AS in_genre;
