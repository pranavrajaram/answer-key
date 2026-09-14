// Callers must order by a stable, unique key before paging.
export async function allRows<T>(query: {
  range(from: number, to: number): PromiseLike<{ data: T[] | null; error: { message: string } | null }>
}): Promise<{ data: T[] }> {
  const rows: T[] = []
  for (;;) {
    const { data, error } = await query.range(rows.length, rows.length + 499)
    if (error) throw new Error(error.message)
    if (!data?.length) return { data: rows }
    rows.push(...data)
  }
}
