<?php

declare(strict_types=1);

namespace App\Controller;

use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\Routing\Attribute\Route;
use Twig\Environment;

/**
 * The three benchmark routes on Symfony.
 *
 * PDO directly instead of Doctrine: the SQL and the number of queries are the
 * same as in the other apps, so the comparison is about the framework.
 */
final class BenchController
{
    private static ?\PDO $pdo = null;

    /** @return list<array{id:int|string,name:string,price:string}> */
    private function rows(): array
    {
        if (!self::$pdo instanceof \PDO) {
            $dsn = sprintf(
                'mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4',
                getenv('BENCH_DB_HOST') ?: '127.0.0.1',
                getenv('BENCH_DB_PORT') ?: '3306',
                getenv('BENCH_DB_NAME') ?: 'polaris_bench',
            );
            self::$pdo = new \PDO($dsn, getenv('BENCH_DB_USER') ?: 'root', getenv('BENCH_DB_PASS') ?: '', [
                \PDO::ATTR_ERRMODE => \PDO::ERRMODE_EXCEPTION,
                \PDO::ATTR_DEFAULT_FETCH_MODE => \PDO::FETCH_ASSOC,
                \PDO::ATTR_EMULATE_PREPARES => false,
            ]);
        }

        return self::$pdo
            ->query('SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20')
            ->fetchAll();
    }

    #[Route('/health', methods: ['GET'])]
    public function health(): JsonResponse
    {
        return new JsonResponse(['ok' => true]);
    }

    #[Route('/items', methods: ['GET'])]
    public function items(): JsonResponse
    {
        return new JsonResponse($this->rows());
    }

    #[Route('/page', methods: ['GET'])]
    public function page(Environment $twig): Response
    {
        return new Response($twig->render('bench.html.twig', [
            'page_title' => 'Bench',
            'items' => $this->rows(),
        ]));
    }
}
