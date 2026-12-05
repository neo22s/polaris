<?php

/*
 * The same three routes, same SQL, same JSON, on Laravel.
 *
 * Closures instead of controllers on purpose: the benchmark measures the
 * framework, not the application structure. setup.sh copies this file over
 * bench/.work/laravel/routes/web.php.
 */

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;

Route::get('/health', fn () => response()->json(['ok' => true]));

Route::get('/items', function () {
    return response()->json(
        DB::select('SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20')
    );
});

Route::get('/page', function () {
    return view('bench', [
        'page_title' => 'Bench',
        'items' => DB::select('SELECT id, name, price FROM bench_items ORDER BY id LIMIT 20'),
    ]);
});
