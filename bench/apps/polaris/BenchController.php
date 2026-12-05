<?php

declare(strict_types=1);

namespace App\Controllers;

use Polaris\Support\Database;
use Polaris\View\View;
use Psr\Http\Message\ResponseInterface as Response;
use Psr\Http\Message\ServerRequestInterface as Request;

/**
 * The three benchmark routes, mounted on a real Polaris site.
 *
 * Deliberately thin: the cost being measured is the kernel (boot, DI,
 * middleware, translator, Twig), not application logic. setup.sh copies this
 * file into bench/.work/polaris/app/Controllers/.
 */
final class BenchController
{
    public function __construct(private View $view, private Database $db)
    {
    }

    public function health(Request $request, Response $response): Response
    {
        $response->getBody()->write('{"ok":true}');

        return $response->withHeader('Content-Type', 'application/json');
    }

    public function items(Request $request, Response $response): Response
    {
        $rows = $this->db->select('SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20');
        $response->getBody()->write((string) json_encode($rows));

        return $response->withHeader('Content-Type', 'application/json');
    }

    public function page(Request $request, Response $response): Response
    {
        return $this->view->render($response, 'bench.twig', [
            'page_title' => 'Bench',
            'items' => $this->db->select('SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20'),
        ]);
    }
}
