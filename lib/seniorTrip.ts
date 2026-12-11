// Senior trip plan: a week in Mexico, then "Friends Trip Draft 2: Japan,
// Vietnam + Thailand" from Mar 28 on.
// Edit this file to change what the Senior Trip tab shows.

export type TravelMode = 'flight' | 'train' | 'car'

export interface TripDay {
  /** YYYY-MM-DD */
  date: string
  sleep: string
  travel?: { mode: TravelMode; route: string; note?: string }
  /** Short bold lead-in, e.g. "Kyoto day trip". */
  headline?: string
  plan: string
}

export interface TripLeg {
  name: string
  country: string
  flag: string
  /** Tailwind color family used for this leg's accents. */
  accent: 'orange' | 'rose' | 'amber' | 'emerald' | 'sky'
  blurb: string
  days: TripDay[]
}

export const TRIP = {
  title: 'Mexico, Japan, Vietnam + Thailand',
  start: '2027-03-21',
  end: '2027-04-15',
  summary:
    'A week at a resort in Puerto Vallarta, then a week in Japan during cherry blossom season (Tokyo, then Osaka with day trips), then Vietnam for the Ha Giang Loop in the northern mountains, then finishing on the beach in Phuket, Thailand.',
}

export const LEGS: TripLeg[] = [
  {
    name: 'Puerto Vallarta',
    country: 'Mexico',
    flag: '🇲🇽',
    accent: 'orange',
    blurb: 'Drive down to Tijuana, then a week at the resort',
    days: [
      {
        date: '2027-03-21',
        sleep: 'Tijuana',
        travel: { mode: 'car', route: 'Drive San Diego → Tijuana' },
        plan: 'Spend the night in Tijuana',
      },
      {
        date: '2027-03-22',
        sleep: 'Resort',
        travel: { mode: 'flight', route: 'Tijuana → Puerto Vallarta' },
        plan: 'Check into the resort',
      },
      { date: '2027-03-23', sleep: 'Resort', plan: 'Resort day' },
      { date: '2027-03-24', sleep: 'Resort', plan: 'Resort day' },
      { date: '2027-03-25', sleep: 'Resort', plan: 'Resort day' },
      { date: '2027-03-26', sleep: 'Resort', plan: 'Resort day' },
      {
        date: '2027-03-27',
        sleep: 'San Diego',
        travel: { mode: 'flight', route: 'Puerto Vallarta → Tijuana' },
        plan: 'Fly back to Tijuana, then drive up to San Diego',
      },
    ],
  },
  {
    name: 'Tokyo',
    country: 'Japan',
    flag: '🇯🇵',
    accent: 'rose',
    blurb: 'Cherry blossoms, Shibuya nights, a Mt. Fuji day trip',
    days: [
      {
        date: '2027-03-28',
        sleep: 'Plane',
        travel: { mode: 'flight', route: 'LAX 10:00am → Tokyo', note: 'lands 2:00pm Mon' },
        plan: '',
      },
      {
        date: '2027-03-29',
        sleep: 'Tokyo',
        plan: 'Land, train into the city (~1 hr), check in around Shinjuku/Shibuya. Dinner at Omoide Yokocho (tiny yakitori alley), easy night',
      },
      {
        date: '2027-03-30',
        sleep: 'Tokyo',
        plan: 'Shibuya Crossing, Harajuku and Takeshita Street, Meiji Shrine. Shibuya Sky at sunset. Night out in Shibuya',
      },
      {
        date: '2027-03-31',
        sleep: 'Tokyo',
        plan: 'Senso-ji temple in Asakusa, cherry blossoms in peak season at Ueno Park or along the Sumida River, teamLab Planets. Golden Gai bar hopping in Shinjuku',
      },
      {
        date: '2027-04-01',
        sleep: 'Tokyo',
        plan: 'Day trip to Mt. Fuji (Lake Kawaguchiko, Chureito Pagoda with cherry blossoms), or Tsukiji Outer Market + Akihabara. Private-room karaoke at night',
      },
    ],
  },
  {
    name: 'Osaka',
    country: 'Japan',
    flag: '🇯🇵',
    accent: 'amber',
    blurb: 'Dotonbori, plus day trips to Kyoto and Nara',
    days: [
      {
        date: '2027-04-02',
        sleep: 'Osaka',
        travel: { mode: 'train', route: 'Bullet train Tokyo → Osaka', note: '~2.5 hr' },
        plan: 'Evening on Dotonbori: neon canals, takoyaki, okonomiyaki. Bars in Namba',
      },
      {
        date: '2027-04-03',
        sleep: 'Osaka',
        headline: 'Kyoto day trip',
        plan: "~30 min by train. Fushimi Inari's red gates early, Kiyomizu-dera, Gion, cherry blossoms on the Philosopher's Path. Back to Osaka for a Saturday night out (Amerikamura)",
      },
      {
        date: '2027-04-04',
        sleep: 'Osaka',
        plan: 'Nara deer park and Todai-ji (giant Buddha) or Arashiyama bamboo grove in Kyoto. Osaka Castle cherry blossoms. Kushikatsu in Shinsekai for the last Japan night',
      },
    ],
  },
  {
    name: 'Ha Giang Loop',
    country: 'Vietnam',
    flag: '🇻🇳',
    accent: 'emerald',
    blurb: 'Three days riding through the northern mountains',
    days: [
      {
        date: '2027-04-05',
        sleep: 'Hanoi (Old Quarter)',
        travel: { mode: 'flight', route: 'Osaka → Hanoi', note: 'direct, ~5 hr' },
        plan: 'Egg coffee, Old Quarter street food, Beer Street. Early night',
      },
      {
        date: '2027-04-06',
        sleep: 'Ha Giang town',
        travel: { mode: 'car', route: 'Private car Hanoi → Ha Giang', note: 'leave 7–8am, ~6 hr' },
        plan: 'Meet the loop company, briefing, meet our easy riders (local drivers we ride behind), store big bags',
      },
      {
        date: '2027-04-07',
        sleep: 'Homestay near Dong Van',
        headline: 'Loop day 1',
        plan: "Bac Sum Pass, Heaven's Gate viewpoint, Twin Mountains, Yen Minh pine forest, up to the Dong Van plateau. Dinner with the host family",
      },
      {
        date: '2027-04-08',
        sleep: 'Homestay in Du Gia',
        headline: 'Loop day 2',
        plan: "Lung Cu flag tower (Vietnam's northernmost point), Hmong King's Palace, Ma Pi Leng Pass, boat through Tu San canyon on the Nho Que River. Homestay party night (karaoke, local rice wine)",
      },
      {
        date: '2027-04-09',
        sleep: 'Ha Giang town',
        headline: 'Loop day 3',
        plan: 'Du Gia waterfall swim, rice terraces and villages, back ~4–5pm. Shower, celebration dinner',
      },
      {
        date: '2027-04-10',
        sleep: 'Hanoi (Old Quarter)',
        travel: { mode: 'car', route: 'Private car Ha Giang → Hanoi', note: 'leave 7–8am, ~6 hr' },
        plan: 'Saturday night in Hanoi: weekend night market, Beer Street, rooftop bars',
      },
    ],
  },
  {
    name: 'Phuket',
    country: 'Thailand',
    flag: '🇹🇭',
    accent: 'sky',
    blurb: 'Pool villa, Phi Phi, Phang Nga Bay, beach days',
    days: [
      {
        date: '2027-04-11',
        sleep: 'Phuket (villa)',
        travel: { mode: 'flight', route: 'Hanoi → Phuket', note: '1 stop in Bangkok, ~6–7 hr' },
        plan: 'Check into a private pool villa for the group, sunset on the beach',
      },
      {
        date: '2027-04-12',
        sleep: 'Phuket (villa)',
        headline: 'Speedboat day to Phi Phi',
        plan: "Maya Bay, Pileh Lagoon, Bamboo Island, snorkeling. Night out on Patong's Bangla Road",
      },
      {
        date: '2027-04-13',
        sleep: 'Phuket (villa)',
        headline: 'Phang Nga Bay',
        plan: 'Sea kayaking through caves and James Bond Island, or speedboat to Krabi and Railay. Muay Thai fight at night',
      },
      {
        date: '2027-04-14',
        sleep: 'Phuket (villa)',
        plan: 'Beach day (Kata or Freedom Beach), jet skis or parasailing, Big Buddha at sunset, beach club',
      },
      {
        date: '2027-04-15',
        sleep: 'Plane',
        travel: { mode: 'flight', route: 'Phuket → LAX', note: '1 stop, ideally an evening flight' },
        plan: 'Morning on the beach first. Land the same day',
      },
    ],
  },
]
