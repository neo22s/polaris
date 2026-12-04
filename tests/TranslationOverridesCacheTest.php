<?php

declare(strict_types=1);

namespace Polaris\Tests;

use PHPUnit\Framework\TestCase;
use Polaris\Repositories\TranslationRepository;
use Polaris\Support\Cache;
use Polaris\Support\Database;
use Polaris\Tests\Support\Integration;

/**
 * The overrides are read through the file cache, and every write invalidates.
 *
 * The stale-read test is the important one: it changes the row behind the
 * repository's back, so only a cached read can still return the old value.
 */
final class TranslationOverridesCacheTest extends TestCase
{
    private ?Database $db = null;

    private ?string $database = null;

    private ?string $cacheDirectory = null;

    protected function setUp(): void
    {
        parent::setUp();

        $this->database = Integration::temporaryDatabaseName();
        $root = Integration::pdo($this);
        $root->exec('CREATE DATABASE IF NOT EXISTS `' . $this->database . '`');

        $this->db = new Database([
            'host' => (string) (getenv('TEST_DB_HOST') ?: '127.0.0.1'),
            'port' => (int) (getenv('TEST_DB_PORT') ?: 3306),
            'database' => $this->database,
            'username' => (string) (getenv('TEST_DB_USERNAME') ?: 'root'),
            'password' => (string) (getenv('TEST_DB_PASSWORD') ?: ''),
        ]);

        $this->db->pdo()->exec((string) file_get_contents(
            dirname(__DIR__) . '/database/upgrades/00000000000001_core.sql',
        ));

        $this->cacheDirectory = sys_get_temp_dir() . '/polaris_translations_' . bin2hex(random_bytes(4));

        if (!is_dir($this->cacheDirectory)) {
            mkdir($this->cacheDirectory, 0775, true);
        }
    }

    protected function tearDown(): void
    {
        if ($this->db !== null && $this->database !== null) {
            $this->db->pdo()->exec('DROP DATABASE IF EXISTS `' . $this->database . '`');
        }

        if ($this->cacheDirectory !== null) {
            foreach (glob($this->cacheDirectory . '/*') ?: [] as $file) {
                @unlink($file);
            }
            @rmdir($this->cacheDirectory);
        }

        parent::tearDown();
    }

    public function testTheOverridesAreReadThroughTheCache(): void
    {
        $repository = $this->repository();
        $repository->set('en', 'common.save', 'Cached');

        $this->assertSame('Cached', $repository->overridesFor('en')['common.save']);

        // Bypass the repository: only a cached read can still see "Cached".
        $this->database()->execute(
            "UPDATE translation_overrides SET value = 'Behind' WHERE locale = 'en' AND translation_key = 'common.save'",
        );
        $this->assertSame('Cached', $repository->overridesFor('en')['common.save']);

        // A write through the repository must invalidate the entry.
        $repository->set('en', 'common.save', 'Fresh');
        $this->assertSame('Fresh', $repository->overridesFor('en')['common.save']);
    }

    public function testDeletingAnOverrideInvalidatesTheCache(): void
    {
        $repository = $this->repository();
        $repository->set('en', 'common.save', 'Cached');
        $this->assertArrayHasKey('common.save', $repository->overridesFor('en'));

        $repository->delete('en', 'common.save');

        $this->assertArrayNotHasKey('common.save', $repository->overridesFor('en'));
    }

    public function testDeletingByIdInvalidatesTheCache(): void
    {
        $repository = $this->repository();
        $repository->set('en', 'common.save', 'Cached');
        $this->assertArrayHasKey('common.save', $repository->overridesFor('en'));

        $row = $this->database()->selectOne(
            "SELECT id FROM translation_overrides WHERE locale = 'en' AND translation_key = 'common.save'",
        );
        $this->assertNotNull($row);

        $this->assertTrue($repository->deleteById((int) $row['id']));
        $this->assertArrayNotHasKey('common.save', $repository->overridesFor('en'));
    }

    private function repository(): TranslationRepository
    {
        $cacheDirectory = $this->cacheDirectory;
        $this->assertNotNull($cacheDirectory);

        return new TranslationRepository($this->database(), new Cache($cacheDirectory, true));
    }

    private function database(): Database
    {
        $database = $this->db;
        $this->assertNotNull($database);

        return $database;
    }
}
