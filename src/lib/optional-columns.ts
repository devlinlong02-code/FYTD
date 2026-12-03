interface WriteResult {
  error: { message: string } | null;
}

/**
 * Inserts a row, tolerating columns whose migration may not be applied yet.
 *
 * PostgREST rejects the whole row for one unknown column. When the error names
 * one of `optional` (column → migration file), only that column is dropped and
 * the insert is retried, so everything else in the row is still saved.
 */
export async function insertWithOptionalColumns<T extends object, R extends WriteResult>(
  row: T,
  optional: Partial<Record<keyof T & string, string>>,
  insert: (row: T) => PromiseLike<R>
): Promise<R> {
  const current = { ...row } as T;
  let result = await insert(current);

  while (result.error) {
    const message = result.error.message ?? "";
    const missing = (Object.keys(optional) as (keyof T & string)[]).find(
      (column) => column in current && message.includes(column)
    );
    if (!missing) break;
    console.warn(`[FYTD] ${missing} was not saved — apply supabase/migrations/${optional[missing]}`);
    delete current[missing];
    result = await insert(current);
  }

  return result;
}
