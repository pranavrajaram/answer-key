// Senior-year bucket list. Items live in Supabase (bucket_items); this file
// holds the shared types plus the original list, which is shown as a
// read-only preview until the tables are set up (see supabase/bucket-list.sql,
// which seeds the same list).

export interface BucketCategory {
  id: string
  name: string
  position: number
}

export interface BucketItem {
  id: string
  title: string
  description: string
  category_id: string | null
  position: number
  done: boolean
  done_at: string | null
  done_by: string | null
}

export interface BucketPhoto {
  id: string
  item_id: string
  path: string
  uploaded_by: string | null
  created_at: string
}

export const PHOTO_BUCKET = 'bucket-list'

/** Container id used for items that aren't in any category yet. */
export const UNSORTED = 'unsorted'

export const DEFAULT_CATEGORIES = ['Priority', 'Planned']

export const ORIGINAL_LIST: { title: string; description?: string }[] = [
  { title: 'Book flights to Michigan' },
  { title: 'Michigan' },
  { title: 'Vegas' },
  { title: 'JTree or Catalina island' },
  { title: 'Group bar crawl starting at noon' },
  { title: 'Alex getting play' },
  { title: 'Sake bomb' },
  { title: 'Southeast Asia trip' },
  { title: 'Group all nighter' },
  { title: 'Some sort of token/gimmick that everyone can take postgrad' },
  { title: 'TJ day trip' },
  { title: 'Hong Kong' },
  { title: 'Seafood boil' },
  { title: 'Kbbq' },
  { title: '10 am-5 pm PB NFL Sunday' },
  { title: '6 person hoop sesh' },
  { title: 'Bottomless mimosas' },
  { title: 'Cheers to the governor' },
  { title: 'Pranav cube redemption' },
  { title: 'NBA game' },
  { title: 'Picture with celebrity' },
  { title: 'Potato chip rock' },
  { title: 'Everyone surfs at least once' },
  { title: 'Karaoke' },
  { title: 'IM basketball shirt' },
  { title: 'Sunset cliffs' },
  { title: 'Grid sleepover' },
  { title: 'Beer Olympics' },
  { title: 'Multiple people black out same night' },
  { title: 'Ethical Olympics', description: '- Split into teams of 2 run hoops pickle spike etc back to back' },
  {
    title: '24 Hr challenge',
    description: [
      '- Triathlon (completely untrained)',
      '- Win a game of fort',
      '- Crush 12 beers each',
      '- Beat MC (massive fade) —> easy dub',
      '- Out to PB and get Fred to kill',
      '- Really up to group vibes we can switch some of these up or add more',
    ].join('\n'),
  },
  { title: 'TMOD pt 3' },
  { title: '9/9/9' },
  { title: 'Go out in LA' },
  { title: 'SC8 pt 2' },
  { title: '50 dollar buy in poker' },
  { title: 'Atherv backflip' },
  { title: 'Malort night' },
  { title: 'Do an assignment without chat' },
  { title: '$100 Secret Santa' },
  { title: 'Barona' },
  { title: 'Get in somewhere with a fake for love of the game' },
  { title: 'Dosas and mimosas' },
  { title: 'Nostalgia smoke sesh behind Marshall' },
  { title: 'Cook off' },
  { title: 'Strava art' },
  { title: 'Make and edit an actual day in the life reel (not just stories)' },
  { title: 'Alex cooks for us' },
  { title: 'San Diego half marathon/marathon (min 52 miles combined) fuck no' },
  { title: 'Gaslamp night out' },
  { title: 'Minimum 10 more pictures with all 6 of us' },
  { title: 'Freestyle cypher' },
  { title: 'Shooting range' },
  { title: '$200+ CV run 😂😂😂😂' },
  { title: 'Sam getting play' },
]

export const PREVIEW_CATEGORIES: BucketCategory[] = DEFAULT_CATEGORIES.map((name, i) => ({
  id: `preview-cat-${i}`,
  name,
  position: i,
}))

export const PREVIEW_ITEMS: BucketItem[] = ORIGINAL_LIST.map((item, i) => ({
  id: `preview-${i + 1}`,
  title: item.title,
  description: item.description ?? '',
  category_id: null,
  position: i,
  done: false,
  done_at: null,
  done_by: null,
}))
