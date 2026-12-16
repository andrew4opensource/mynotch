import { Faq } from "@/components/site/Faq";
import { Features } from "@/components/site/Features";
import { Footer } from "@/components/site/Footer";
import { Hero } from "@/components/site/Hero";
import { Nav } from "@/components/site/Nav";
import { OpenSource } from "@/components/site/OpenSource";
import { Privacy } from "@/components/site/Privacy";
import { TrySection } from "@/components/site/TrySection";

export default function Home() {
  return (
    <>
      <Nav />
      <main>
        <Hero />
        <TrySection />
        <Features />
        <Privacy />
        <OpenSource />
        <Faq />
      </main>
      <Footer />
    </>
  );
}
