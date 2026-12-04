<?php

declare(strict_types=1);

namespace Polaris\Repositories;

use Polaris\Support\Cache;
use Polaris\Support\Clock;
use Polaris\Support\Database;

/**
 * Database access for `translation_overrides`.
 *
 * The shipped translations are PHP files in resources/lang. This repository
 * only holds the admin-edited overrides layered on top of them, so a site can
 * reword a string without editing a file.
 *
 * Reads go through the file cache: the overrides change when an admin saves a
 * form, not on every request, and a database connection per page was the
 * single largest cost in the kernel benchmark. Writes invalidate the entry, so
 * the editor still sees the new value immediately. The TTL is a safety net for
 * a row changed directly in SQL, or for a second host with its own file cache.
 */
final class TranslationRepository
{
    /** Safety net only: every write through this repository invalidates first. */
    private const CACHE_TTL = 3600;

    private const KEY_PREFIX = 'translations.overrides.';

    public function __construct(
        private Database $db,
        private ?Cache $cache = null,
    ) {
    }

    /**
     * Overrides for a single locale as key => value.
     *
     * @return array<string,string>
     */
    public function overridesFor(string $locale): array
    {
        if ($this->cache === null) {
            return $this->queryOverrides($locale);
        }

        /** @var array<string,string> $overrides */
        $overrides = $this->cache->remember(
            self::KEY_PREFIX . $locale,
            self::CACHE_TTL,
            fn (): array => $this->queryOverrides($locale),
        );

        return $overrides;
    }

    /**
     * All overrides grouped by locale: [locale => [key => value]].
     *
     * @return array<string,array<string,string>>
     */
    public function allGroupedByLocale(): array
    {
        if ($this->cache === null) {
            return $this->queryAllGroupedByLocale();
        }

        /** @var array<string,array<string,string>> $grouped */
        $grouped = $this->cache->remember(
            self::KEY_PREFIX . 'all',
            self::CACHE_TTL,
            fn (): array => $this->queryAllGroupedByLocale(),
        );

        return $grouped;
    }

    public function deleteById(int $id): bool
    {
        $row = $this->db->selectOne(
            'SELECT id, locale FROM translation_overrides WHERE id = :id',
            ['id' => $id],
        );

        if ($row === null) {
            return false;
        }

        $this->db->execute('DELETE FROM translation_overrides WHERE id = :id', ['id' => $id]);
        $this->forget((string) $row['locale']);

        return true;
    }

    public function set(string $locale, string $key, string $value): void
    {
        $this->db->execute(
            'INSERT INTO translation_overrides (locale, translation_key, value, updated_at)
             VALUES (:locale, :key, :value, :updated_at)
             ON DUPLICATE KEY UPDATE value = VALUES(value), updated_at = VALUES(updated_at)',
            [
                'locale' => $locale,
                'key' => $key,
                'value' => $value,
                'updated_at' => Clock::now(),
            ],
        );

        $this->forget($locale);
    }

    public function delete(string $locale, string $key): void
    {
        $this->db->execute(
            'DELETE FROM translation_overrides WHERE locale = :locale AND translation_key = :key',
            ['locale' => $locale, 'key' => $key],
        );

        $this->forget($locale);
    }

    public function count(): int
    {
        return (int) $this->db->selectOne('SELECT COUNT(*) AS c FROM translation_overrides')['c'];
    }

    /**
     * Drop both the locale entry and the full listing.
     *
     * The editor lists every locale at once, so a write for one locale also
     * makes the combined entry stale.
     */
    private function forget(string $locale): void
    {
        if ($this->cache === null) {
            return;
        }

        $this->cache->forget(self::KEY_PREFIX . $locale);
        $this->cache->forget(self::KEY_PREFIX . 'all');
    }

    /** @return array<string,string> */
    private function queryOverrides(string $locale): array
    {
        $rows = $this->db->select(
            'SELECT translation_key, value FROM translation_overrides WHERE locale = :locale',
            ['locale' => $locale],
        );

        $out = [];
        foreach ($rows as $row) {
            $out[$row['translation_key']] = (string) $row['value'];
        }

        return $out;
    }

    /** @return array<string,array<string,string>> */
    private function queryAllGroupedByLocale(): array
    {
        $rows = $this->db->select('SELECT locale, translation_key, value FROM translation_overrides');

        $out = [];
        foreach ($rows as $row) {
            $out[$row['locale']][$row['translation_key']] = (string) $row['value'];
        }

        return $out;
    }
}
