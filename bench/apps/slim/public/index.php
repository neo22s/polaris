<?php

declare(strict_types=1);

/*
 * Slim 4 bare: the framework Polaris is built on, with no kernel on top.
 *
 * This is the ceiling for Polaris in the comparison: same router, same PSR-7
 * implementation, no middleware, no DI container, no translator, no service
 * providers. The autoloader is Polaris's vendor directory on purpose, so the
 * only variable is the application code.
 */

use Psr\Http\Message\ResponseInterface as Response;
use Psr\Http\Message\ServerRequestInterface as Request;
use Slim\Factory\AppFactory;
use Twig\Environment;
use Twig\Loader\FilesystemLoader;

require dirname(__DIR__, 2) . '/polaris/vendor/autoload.php';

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

$cacheDir = dirname(__DIR__) . '/var/cache/twig';
if (!is_dir($cacheDir)) {
    mkdir($cacheDir, 0o777, true);
}

$twig = new Environment(new FilesystemLoader(dirname(__DIR__) . '/templates'), [
    'cache' => $cacheDir,
    'autoescape' => 'html',
    'debug' => false,
]);

$app = AppFactory::create();
$app->addRoutingMiddleware();
$app->addErrorMiddleware(false, false, false);

$app->get('/health', static function (Request $request, Response $response): Response {
    $response->getBody()->write('{"ok":true}');

    return $response->withHeader('Content-Type', 'application/json');
});

$app->get('/items', static function (Request $request, Response $response): Response {
    $response->getBody()->write((string) json_encode(benchRows()));

    return $response->withHeader('Content-Type', 'application/json');
});

$app->get('/page', static function (Request $request, Response $response) use ($twig): Response {
    $body = $twig->render('bench.twig', [
        'page_title' => 'Bench',
        'items' => benchRows(),
    ]);
    $response->getBody()->write($body);

    return $response->withHeader('Content-Type', 'text/html; charset=utf-8');
});

$app->run();
