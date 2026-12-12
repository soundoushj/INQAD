import Header from '../components/Header'
import Hero from '../components/Hero'
import News from '../components/News'
import { About, Features, How } from '../components/Sections'
import Contact from '../components/Contact'
import Footer from '../components/Footer'
import useReveal from '../components/useReveal'

export default function Landing({ notify }) {
  useReveal()
  return <>
    <div className="top-area" id="top"><Header notify={notify} /><Hero notify={notify} /></div>
    <main><News /><About /><Features /><How /><Contact notify={notify} /></main>
    <Footer notify={notify} />
  </>
}
