<?php

declare(strict_types=1);

/*
 * S1/S2/S3 with no framework at all: the floor of the comparison.
 *
 * Every app in this benchmark exposes the same three routes and returns the
 * same payload, so the numbers are comparable. This file is copied to
 * bench/.work/raw/index.php by setup.sh.
 */

function benchPdo(): PDO
{
    static $pdo = null;

    if ($pdo instanceof PDO) {
        return $pdo;
    }

    $dsn = sprintf(
        'mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4',
        getenv('BENCH_DB_HOST') ?: '127.0.0.1',
        getenv('BENCH_DB_PORT') ?: '3306',
        getenv('BENCH_DB_NAME') ?: 'polaris_bench',
    );

    $pdo = new PDO($dsn, getenv('BENCH_DB_USER') ?: 'root', getenv('BENCH_DB_PASS') ?: '', [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);

    return $pdo;
}

/** @return list<array{id:int|string,name:string,price:string}> */
function benchRows(): array
{
    return benchPdo()
        ->query('SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20')
        ->fetchAll();
}

$path = parse_url((string) ($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH);

if ($path === '/health') {
    header('Content-Type: application/json');
    echo '{"ok":true}';

    return;
}

if ($path === '/items') {
    header('Content-Type: application/json');
    echo json_encode(benchRows(), JSON_THROW_ON_ERROR);

    return;
}

if ($path === '/page') {
    header('Content-Type: text/html; charset=utf-8');
    echo "<!doctype html><html><head><title>Bench</title></head><body><h1>Bench</h1><table>";
    foreach (benchRows() as $item) {
        echo '<tr><td>' . htmlspecialchars((string) $item['id']) . '</td><td>'
            . htmlspecialchars((string) $item['name']) . '</td><td>'
            . htmlspecialchars((string) $item['price']) . '</td></tr>';
    }
    echo '</table></body></html>';

    return;
}

http_response_code(404);
echo 'Not found';
