// 앱에서 가격까지 찾지 못하는 쇼핑몰. 찾는 말을 넣은 검색 화면을 연다 [D-20261231-28].
// 주소는 2026-12-31에 하나씩 열어 확인했다. 못 찾은 곳: 다산에듀, 아트릭스.

/// 이름과 검색 주소. 주소 끝에 찾는 말을 붙인다.
const shops = {
  'electronic': {
    '디바이스마트': 'https://www.devicemart.co.kr/goods/search?search_text=',
    '오픈아이디어': 'https://openidea.co.kr/goods/list?keyword=',
    'IC114': 'https://www.ic114.com/WebSite/theme/001/default.aspx',
    '내써팝': 'https://nasspop.com/product/search.html?keyword=',
    '한국미스미': 'https://kr.misumi-ec.com/vona2/result/?Keyword=',
    '로보티즈': 'https://shop-kr.robotis.com/model/search.php?sfl=wr_subject%7C%7Cwr_content&sop=and&stx=',
    '메카솔루션': 'https://mechasolution.com/goods/goods_search.php?keyword=',
    '모터뱅크': 'https://www.motorbank.kr/goods/goods_search.php?keyword=',
    '엘레파츠': 'https://www.eleparts.co.kr/goods/search?search_text=',
    '에듀이노': 'https://eduino.kr/product/search.html?keyword=',
    '타미야몰': 'https://www.kidult-hobby.co.kr/goods/goods_search.php?keyword=',
    '다두이노': 'https://www.daduino.co.kr/product/search.html?keyword=',
    '팰콘샵': 'https://www.falconshop.co.kr/shop/goods/goods_search.php?searched=Y&sword=',
    '엑스캅터': 'https://www.xcopter.com/product/search.html?keyword=',
    '드론사커몰': 'https://dronesoccermall.com/goods/goods_search.php?keyword=',
    '나비엠알오': 'https://www.navimro.com/s/?q=',
  },
  'goods': {
    '11번가': 'https://search.11st.co.kr/Search.tmall?kwd=',
    '옥션': 'https://www.auction.co.kr/n/search?keyword=',
    '지마켓': 'https://www.gmarket.co.kr/n/search?keyword=',
    '다나와': 'https://search.danawa.com/dsearch.php?query=',
    '알라딘': 'https://www.aladin.co.kr/search/wsearchresult.aspx?SearchTarget=All&SearchWord=',
    '오늘의집': 'https://ohou.se/search/index?query=',
    '롯데온': 'https://www.lotteon.com/csearch/search/search?render=search&platform=pc&mallId=1&q=',
    '이마트몰': 'https://emart.ssg.com/search.ssg?target=all&query=',
    '신세계몰(SSG)': 'https://www.ssg.com/search.ssg?target=all&query=',
    '예스24': 'https://www.yes24.com/product/search?domain=ALL&query=',
  },
};

/// 주소로 찾는 말을 받는 곳인지. IC114는 첫 화면의 칸에 직접 적어야 한다.
bool takesWord(String url) => url.endsWith('=');

String shopLink(String url, String word) => takesWord(url) ? url + Uri.encodeComponent(word.trim()) : url;
