// 5.1 PageRank на графі фільмів

// Крок 1: матеріалізуємо ребра фільм-фільм через спільних користувачів
MATCH (m1:Movie)<-[r1:RATED]-(u:User)-[r2:RATED]->(m2:Movie)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND id(m1) < id(m2)
WITH m1, m2, count(u) AS weight
WHERE size([(m1)<-[:RATED]-() | 1]) > 20
  AND size([(m2)<-[:RATED]-() | 1]) > 20
WITH m1, m2, weight
ORDER BY weight DESC
LIMIT 5000
MERGE (m1)-[co:CO_RATED]-(m2)
SET co.weight = weight;

// Крок 2: проєкція графа фільмів у пам'яті GDS
CALL gds.graph.project(
  'movieGraph',
  'Movie',
  { CO_RATED: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount;

// Крок 3: PageRank (вага ребра = кількість спільних задоволених користувачів)
CALL gds.pageRank.stream('movieGraph', { relationshipWeightProperty: 'weight' })
YIELD nodeId, score
WITH gds.util.asNode(nodeId) AS m, score
RETURN m.title AS movie, round(score, 6) AS pageRank
ORDER BY pageRank DESC
LIMIT 20;

// Крок 4: прибирання
CALL gds.graph.drop('movieGraph');
MATCH ()-[co:CO_RATED]-() DELETE co;


// ===================== 5.2 Louvain — спільноти користувачів =====================

// Крок 1: матеріалізуємо ребра користувач-користувач через спільні фільми
MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND id(u1) < id(u2)
WITH u1, u2, count(m) AS weight
ORDER BY weight DESC
LIMIT 5000
MERGE (u1)-[sim:SIMILAR]-(u2)
SET sim.weight = weight;

// Крок 2: проєкція
CALL gds.graph.project(
  'userSimilarity',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount;

// Крок 3: Louvain — кластери користувачів
CALL gds.louvain.stream('userSimilarity', { relationshipWeightProperty: 'weight' })
YIELD nodeId, communityId
WITH communityId, count(*) AS cluster_size
ORDER BY cluster_size DESC
LIMIT 10
RETURN communityId, cluster_size;

// Modularity (якість розбиття)
CALL gds.louvain.stats('userSimilarity', { relationshipWeightProperty: 'weight' })
YIELD communityCount, modularity;

// Крок 4: топ-3 жанри для 10 найбільших спільнот
CALL gds.louvain.stream('userSimilarity', { relationshipWeightProperty: 'weight' })
YIELD nodeId, communityId
WITH gds.util.asNode(nodeId) AS u, communityId
WITH communityId, count(*) AS cluster_size, collect(u) AS users
ORDER BY cluster_size DESC
LIMIT 10
UNWIND users AS u
MATCH (u)-[r:RATED]->(m:Movie)-[:IN_GENRE]->(g:Genre)
WHERE r.rating >= 4
WITH communityId, cluster_size, g.name AS genre, count(*) AS genre_score
ORDER BY communityId, genre_score DESC
WITH communityId, cluster_size, collect({genre: genre, score: genre_score})[..3] AS top_genres
RETURN communityId, cluster_size, top_genres;

// Крок 5: прибирання
CALL gds.graph.drop('userSimilarity');
MATCH ()-[sim:SIMILAR]-() DELETE sim;


// ===================== 5.3 Dijkstra — найкоротший шлях між користувачами =====================

// Крок 1–2: пересоздаємо граф (якщо видалили після Louvain)
MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND id(u1) < id(u2)
WITH u1, u2, count(m) AS weight
ORDER BY weight DESC
LIMIT 5000
MERGE (u1)-[sim:SIMILAR]-(u2)
SET sim.weight = weight;

CALL gds.graph.project(
  'userGraph',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED' } }
)
YIELD graphName, nodeCount, relationshipCount;

// Крок 3: Dijkstra — шлях між двома користувачами (кожне ребро = 1 hop)
// Пари 4169/1680 і 4277/4169 — є в SIMILAR-графі після materialization
MATCH (source:User {id: '4169'})
MATCH (target:User {id: '1680'})
CALL gds.shortestPath.dijkstra.stream('userGraph', {
  sourceNode: source,
  targetNode: target
})
YIELD totalCost, nodeIds
RETURN totalCost AS path_length_hops,
       [id IN nodeIds | gds.util.asNode(id).id] AS user_path;

// Крок 4: перевірка кількох пар (користувачі з найбільшою активністю)
UNWIND [
  {from: '4169', to: '1680'},
  {from: '4277', to: '4169'},
  {from: '4169', to: '3032'},
  {from: '1680', to: '4277'}
] AS pair
MATCH (source:User {id: pair.from})
MATCH (target:User {id: pair.to})
CALL gds.shortestPath.dijkstra.stream('userGraph', {
  sourceNode: source,
  targetNode: target
})
YIELD totalCost
RETURN pair.from AS user_from, pair.to AS user_to, totalCost AS hops;

// Крок 5: прибирання
CALL gds.graph.drop('userGraph');
MATCH ()-[sim:SIMILAR]-() DELETE sim;
