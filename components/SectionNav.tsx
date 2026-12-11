'use client'

import Link from 'next/link'
import { usePathname } from 'next/navigation'

// Top-level sections of the site. "Answer Key" holds the original
// Markets / Stocks / Activity / Stats tabs; everything else gets its own page.
const sections: { label: string; href: string | null; match: (path: string) => boolean }[] = [
  { label: 'Answer Key', href: '/', match: path => !['/hoops', '/bucket-list', '/senior-trip'].some(p => path.startsWith(p)) },
  { label: 'Hoops', href: '/hoops', match: path => path.startsWith('/hoops') },
  { label: 'Bucket List', href: '/bucket-list', match: path => path.startsWith('/bucket-list') },
  { label: 'Senior Trip', href: '/senior-trip', match: path => path.startsWith('/senior-trip') },
]

export default function SectionNav() {
  const pathname = usePathname()

  return (
    <nav className="ak-container -mb-px flex gap-5 overflow-x-auto text-sm sm:gap-7" aria-label="Sections">
      {sections.map(section => {
        if (!section.href) {
          return (
            <span
              key={section.label}
              title="Coming soon"
              className="flex shrink-0 cursor-default items-center gap-1.5 whitespace-nowrap border-b-2 border-transparent pb-2.5 pt-1 font-medium text-stone-300 dark:text-stone-600"
            >
              {section.label}
              <span className="rounded-full bg-stone-200/70 px-1.5 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-stone-400 dark:bg-stone-800 dark:text-stone-500">
                soon
              </span>
            </span>
          )
        }
        const active = section.match(pathname)
        return (
          <Link
            key={section.label}
            href={section.href}
            prefetch
            aria-current={active ? 'page' : undefined}
            className={`shrink-0 whitespace-nowrap border-b-2 pb-2.5 pt-1 font-semibold transition-colors ${
              active
                ? 'border-teal-700 text-stone-950 dark:border-teal-400 dark:text-stone-50'
                : 'border-transparent text-stone-500 hover:text-stone-900 dark:text-stone-400 dark:hover:text-stone-100'
            }`}
          >
            {section.label}
          </Link>
        )
      })}
    </nav>
  )
}
